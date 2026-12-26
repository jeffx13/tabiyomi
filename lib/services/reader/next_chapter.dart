import 'package:collection/collection.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/reader/chapter_progress.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

bool canOpenChapter(Manga manga, Chapter chapter) =>
    (manga.isLocalArchive ?? false) ||
    downloadRepository.getByChapterId(chapter.id)?.isDownload == true ||
    sourceRepository.hasSourceOf(manga);

Chapter? resumeChapterFor(Manga manga, {required bool incognito}) {
  if (incognito || manga.id == null) return null;
  final history = historyRepository.findByMangaId(manga.id!);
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
