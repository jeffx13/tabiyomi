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
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

bool canOpenChapter(Manga manga, Chapter chapter) =>
    (manga.isLocalArchive ?? false) ||
    downloadRepository.getByChapterId(chapter.id)?.isDownload == true ||
    sourceRepository.hasSourceOf(manga);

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

Chapter pickUpAfter(Manga manga, Chapter last) {
  if (!isFinished(manga.itemType, last)) return last;
  final ordered = manga.getChapterListForReading(current: last);
  final i = ordered.indexWhere((c) => c.id == last.id);
  if (i < 0 || i + 1 >= ordered.length) return last;
  final next = ordered[i + 1];
  if (isPastStart(manga.itemType, next.lastPageRead)) return next;
  return ordered
      .skip(i + 1)
      .firstWhere((c) => !(c.isRead ?? false), orElse: () => next);
}

final pickUpsProvider = Provider((ref) => PickUps());

class PickUps {
  final _kept = <int, (Object, Chapter)>{};

  Chapter after(Manga manga, Chapter last) {
    if (!isFinished(manga.itemType, last)) return last;
    final settings = settingsRepository.current;
    if (_hidesByMarks(settings, manga.id!)) return pickUpAfter(manga, last);
    final asOf = (
      last.id,
      chapterRepository.countedByMangaId(manga.id),
      chapterRepository.countReadByMangaId(manga.id),
      settings.updatedAt,
      _ownFilters(settings, manga.id!),
    );
    if (_kept[manga.id] case (final known, final next) when known == asOf) {
      return chapterRepository.findByIdSync(next.id!) ?? next;
    }
    final next = pickUpAfter(manga, last);
    _kept[manga.id!] = (asOf, next);
    return next;
  }

  static bool _hidesByMarks(Settings settings, int id) =>
      (settings.chapterFilterBookmarkedList ?? const []).any(
        (e) => e.mangaId == id && e.type != 0,
      ) ||
      (settings.chapterFilterDownloadedList ?? const []).any(
        (e) => e.mangaId == id && e.type != 0,
      );

  static String _ownFilters(Settings settings, int id) => [
    settings.filterScanlatorList
        ?.where((e) => e.mangaId == id)
        .firstOrNull
        ?.scanlators,
    settings.chapterFilterUnreadList
        ?.where((e) => e.mangaId == id)
        .firstOrNull
        ?.type,
  ].join();
}

Chapter? firstUnreadChapterFor(Manga manga) {
  final ordered = manga.getChapterListForReading();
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
  );
  bool unread(Chapter c) => !(c.isRead ?? false);
  final after = last == null
      ? 0
      : ordered.indexWhere((c) => c.id == last.id) + 1;
  return ordered.skip(after).where(unread).firstOrNull ??
      ordered.where(unread).firstOrNull;
}
