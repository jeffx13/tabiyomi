import 'dart:async';

import 'package:collection/collection.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/changed_part_repository.dart';
import 'package:mangayomi/repositories/chapter_consolidation.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/downloads_by_title.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/services/reader/chapter_progress.dart';
import 'package:mangayomi/utils/chapter_order.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/toast.dart';

List<Chapter> unlistedChapters(Manga manga) {
  bool gone(Chapter c) => c.isUnlisted ?? false;
  if (!manga.chapters.any(gone)) return const [];
  final open = chapterRepository.openIds();
  return [
    for (final c in manga.chaptersInOrder())
      if (gone(c) && !open.contains(c.id) && !isDownloadScheduled(c.id)) c,
  ];
}

String chaptersBack(AppLocalizations l10n, Manga manga, int count) =>
    l10n.chapters_back_at_source(
      countOfChapters(l10n, manga.itemType, count),
      manga.source ?? '',
    );

Future<void> removeChaptersWithUndo(Manga manga, List<Chapter> asked) async {
  final chapters = [
    for (final c in asked)
      if (chapterRepository.findByIdSync(c.id!)?.isUnlisted ?? false) c,
  ];
  if (chapters.isEmpty) {
    if (asked.isNotEmpty) {
      botToast(
        localizedMessage((l10n) => chaptersBack(l10n, manga, asked.length)),
      );
    }
    return;
  }
  final finished = downloadRepository.getDownloadedIdsAmong([
    for (final c in chapters) c.id!,
  ]);
  for (final c in chapters) {
    if (!finished.contains(c.id)) await c.deleteDownloadedFiles();
  }
  final downloads = await DownloadRemoval.begin([
    for (final c in chapters)
      if (finished.contains(c.id)) c,
  ]);
  final removal = _Removal(manga);
  try {
    await chapterRepository.writeTransaction(
      () => removal.take({for (final c in chapters) c.id!}),
    );
  } catch (_) {
    await downloads.undo();
    rethrow;
  }
  toastWithUndo(
    localizedMessage(
      (l10n) => l10n.chapters_removed(
        countOfChapters(l10n, manga.itemType, chapters.length),
      ),
    ),
    act: () {
      unawaited(downloads.commit());
      for (final c in chapters) {
        unawaited(ChapterCache().remove(c));
      }
    },
    undo: () async {
      await chapterRepository.writeTransaction(removal.undo);
      await downloads.undo();
    },
  );
}

class _Removal {
  _Removal(this._title);

  final Manga _title;
  final int _at = DateTime.now().millisecondsSinceEpoch;
  final _chapters = <Chapter>[];
  final _updates = <Update>[];

  final _copies = <int, Chapter>{};

  final _places = <int, int>{};

  void take(Set<int> ids) {
    final all = chapterRepository.getAllByMangaId(_title.id);
    final order = ChapterOrder(_title.name ?? '', withoutTrailers(all));
    _moveHistory(ids, order.chapters, _handOver(ids, order));
    for (final update in updateRepository.getAllByMangaId(_title.id)) {
      update.chapter.loadSync();
      if (!ids.contains(update.chapter.value?.id)) continue;
      _updates.add(update);
      updateRepository.deleteSync(update.id!);
      changedPartRepository.recordRemoval(
        ActionType.removeUpdate,
        update.id,
        update.clientId,
      );
    }
    for (final chapter in all) {
      if (!ids.contains(chapter.id)) continue;
      _chapters.add(chapter);
      chapterRepository.deleteSync(chapter.id!);
      changedPartRepository.recordRemoval(
        ActionType.removeChapter,
        chapter.id,
        chapter.clientId,
      );
    }
  }

  bool _begun(Chapter c) =>
      (c.isRead ?? false) || isPastStart(_title.itemType, c.lastPageRead);

  Map<int?, Chapter> _handOver(Set<int> ids, ChapterOrder order) {
    final staying = [
      for (final c in order.chapters)
        if (!ids.contains(c.id)) c,
    ].groupListsBy(order.numberOf);
    final copies = <int?, Chapter>{};
    for (final chapter in order.chapters) {
      if (!ids.contains(chapter.id)) continue;
      final copy = staying[order.numberOf(chapter)]?.firstWhereOrNull(
        (c) => order.areCopies(chapter, c),
      );
      if (copy == null) continue;
      copies[chapter.id] = copy;
      if (!_begun(chapter) &&
          !(chapter.isBookmarked ?? false) &&
          (chapter.annotations ?? '').isEmpty) {
        continue;
      }
      _copies[copy.id!] ??= chapterRepository.findByIdSync(copy.id!)!;
      final place = copy.lastPageRead;
      mergeChapterProgress(copy, [copy, chapter]);
      if (copy.lastPageRead == place) {
        copy.touch(_at);
      } else {
        copy
          ..position = chapter.position
          ..updatedAt = _at;
      }
      chapterRepository.putSync(copy);
    }
    return copies;
  }

  void _moveHistory(
    Set<int> ids,
    List<Chapter> story,
    Map<int?, Chapter> copies,
  ) {
    bool stays(Chapter c) => !ids.contains(c.id);
    for (final history in historyRepository.getAllByMangaId(_title.id)) {
      history.chapter.loadSync();
      final id = history.chapterId ?? history.chapter.value?.id;
      if (!ids.contains(id)) continue;
      final at = story.indexWhere((c) => c.id == id);
      final before = (at < 0 ? story : story.take(at)).where(stays);
      final next =
          copies[id] ??
          before.lastWhereOrNull(_begun) ??
          story.skip(at + 1).firstWhereOrNull(stays) ??
          before.lastOrNull;
      if (next == null) continue;
      _places[history.id!] = id!;
      _pointAt(history, next, _at);
    }
  }

  void _pointAt(History history, Chapter chapter, int now) {
    historyRepository.putSync(
      history
        ..chapterId = chapter.id
        ..chapter.value = chapter
        ..updatedAt = now,
    );
    history.chapter.saveSync();
  }

  void undo() {
    final now = DateTime.now().millisecondsSinceEpoch;
    // Date after the removal, other devices may already have it
    for (final chapter in _chapters) {
      chapterRepository.putSync(chapter..touch(now));
      chapter.manga
        ..value = _title
        ..saveSync();
      changedPartRepository.withdraw(
        ActionType.removeChapter,
        chapter.id,
        chapter.clientId,
      );
    }
    for (final copy in _copies.values) {
      if (chapterRepository.findByIdSync(copy.id!)?.updatedAt == _at) {
        chapterRepository.putSync(copy..touch(now));
      }
    }
    for (final history in historyRepository.getAllByMangaId(_title.id)) {
      final was = _places[history.id];
      if (was == null || history.updatedAt != _at) continue;
      _pointAt(history, chapterRepository.findByIdSync(was)!, now);
    }
    for (final update in _updates) {
      updateRepository.putSync(update..updatedAt = now);
      update.chapter
        ..value = chapterRepository.findByIdSync(update.chapter.value!.id!)
        ..saveSync();
      changedPartRepository.withdraw(
        ActionType.removeUpdate,
        update.id,
        update.clientId,
      );
    }
  }
}
