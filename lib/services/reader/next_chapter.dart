import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/reader/chapter_progress.dart';
import 'package:mangayomi/services/reader/locked_chapters.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

bool canOpenChapter(Manga manga, Chapter chapter) =>
    (manga.isLocalArchive ?? false) ||
    downloadRepository.getByChapterId(chapter.id)?.isDownload == true ||
    sourceRepository.hasSourceOf(manga);

Chapter? openableAt(Manga manga, Chapter wanted) {
  if (canOpenChapter(manga, wanted)) return wanted;
  final ordered = withoutTrailers(manga.chaptersInOrder());
  final downloaded = downloadRepository.getDownloadedIdsAmong([
    for (final c in ordered) c.id!,
  ]);
  final at = ordered.indexWhere((c) => c.id == wanted.id);
  bool has(Chapter c) => downloaded.contains(c.id);
  return ordered.skip(at + 1).firstWhereOrNull(has) ??
      ordered.take(at < 0 ? 0 : at).lastWhereOrNull(has);
}

Chapter? resumeChapterFor(Manga manga, {required bool incognito}) {
  if (incognito || manga.id == null) return null;
  final history = historyRepository.findListed(manga.id!);
  if (history == null) return null;
  if (!history.chapter.isLoaded) history.chapter.loadSync();
  return history.chapter.value;
}

Chapter? resumeTargetFor(Manga manga, {required bool incognito}) {
  final last = resumeChapterFor(manga, incognito: incognito);
  return last == null ? null : pickUpAfter(manga, last);
}

Chapter? repeatTargetFor(
  Manga manga, {
  required bool incognito,
  Chapter Function(Manga manga, Chapter last) after = pickUpAfter,
}) {
  final last = resumeChapterFor(manga, incognito: incognito);
  if (last == null) return null;
  final history = historyRepository.findListed(manga.id!)!;
  if (!(history.again ?? false) || (history.offContinue ?? false)) return null;
  final next = after(manga, last);
  return next.id == last.id && isFinished(manga.itemType, last) ? null : next;
}

Chapter pickUpAfter(Manga manga, Chapter last, {bool toDownload = false}) {
  if (!isFinished(manga.itemType, last)) return last;
  final ordered = manga.getChapterListForReading(
    current: last,
    toDownload: toDownload,
  );
  final i = ordered.indexWhere((c) => c.id == last.id);
  if (i < 0 || i + 1 >= ordered.length) return last;
  final next = ordered[i + 1];
  if (lockOf(next) != null) return last;
  if (isPastStart(manga.itemType, next.lastPageRead)) return next;
  final unread = ordered
      .skip(i + 1)
      .firstWhereOrNull((c) => !(c.isRead ?? false));
  return unread == null || lockOf(unread) != null ? next : unread;
}

Chapter? lockedNextOf(Manga manga, {required bool incognito}) {
  if (!manga.chapters.any((c) => c.locked != null)) return null;
  final last = resumeChapterFor(manga, incognito: incognito);
  if (last == null) {
    final first = firstUnreadChapterFor(manga);
    return first != null && !(first.isRead ?? false) && lockOf(first) != null
        ? first
        : null;
  }
  if (!isFinished(manga.itemType, last)) {
    return lockOf(last) == null ? null : last;
  }
  return pickUpAfter(manga, last).id == last.id
      ? manga.lockedAfter(last)
      : null;
}

final pickUpsProvider = Provider((ref) {
  final pickUps = PickUps();
  final changes = downloadRepository.watchDownloadedChanges().listen(
    (_) => pickUps.downloads++,
  );
  ref.onDispose(changes.cancel);
  return pickUps;
});

class PickUps {
  final _kept = <int, (Object, Chapter)>{};

  var downloads = 0;

  Chapter after(Manga manga, Chapter last) {
    if (!isFinished(manga.itemType, last)) return last;
    final settings = settingsRepository.current;
    if (_byBookmarks(settings, manga)) return pickUpAfter(manga, last);
    final locked = chapterRepository.countLockedByMangaId(manga.id);
    final asOf = (
      last.id,
      chapterRepository.countedByMangaId(manga.id),
      chapterRepository.countReadByMangaId(manga.id),
      locked,
      settings.updatedAt,
      _ownFilters(settings, manga.id!),
      manga.goesByDownloads || locked > 0 ? downloads : null,
    );
    if (_kept[manga.id] case (final known, final next) when known == asOf) {
      return chapterRepository.findByIdSync(next.id!) ?? next;
    }
    final next = pickUpAfter(manga, last);
    _kept[manga.id!] = (asOf, next);
    return next;
  }

  static bool _byBookmarks(Settings settings, Manga manga) =>
      (settings.chapterFilterBookmarkedList ?? const []).any(
        (e) => e.mangaId == manga.id && e.type != 0,
      );

  static String _ownFilters(Settings settings, int id) => [
    settings.hiddenGroupsOf(id),
    settings.chapterFilterUnreadList
        ?.where((e) => e.mangaId == id)
        .firstOrNull
        ?.type,
    settings.chapterFilterDownloadedList
        ?.where((e) => e.mangaId == id)
        .firstOrNull
        ?.type,
  ].join(' ');
}

Chapter? firstUnreadChapterFor(Manga manga) {
  var ordered = manga.getChapterListForReading();
  if (ordered.isEmpty) ordered = withoutTrailers(manga.chaptersInOrder());
  if (ordered.isEmpty) return null;
  return ordered.firstWhere(
    (c) => !(c.isRead ?? false),
    orElse: () => ordered.first,
  );
}

Chapter? openingChapterFor(
  Manga manga, {
  required bool incognito,
  bool unreadOnly = false,
  bool toDownload = false,
}) {
  final last = resumeChapterFor(manga, incognito: incognito);
  bool begun(Chapter c) =>
      c.lastPageRead != '1' && (double.tryParse(c.lastPageRead ?? '') ?? 0) > 0;
  if (last == null &&
      !withoutTrailers(manga.chapters)
          .any((c) => (c.isRead ?? false) || begun(c))) {
    return null;
  }
  if (last != null &&
      !(unreadOnly ? last.isRead ?? false : isFinished(manga.itemType, last))) {
    return last;
  }
  final ordered = manga.getChapterListForReading(
    current: last,
    followSkipSettings: false,
    toDownload: toDownload,
  );
  bool unread(Chapter c) => !(c.isRead ?? false);
  final after = last == null
      ? 0
      : ordered.indexWhere((c) => c.id == last.id) + 1;
  return ordered.skip(after).where(unread).firstOrNull ??
      ordered.where(unread).firstOrNull;
}
