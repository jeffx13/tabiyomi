import 'package:collection/collection.dart';
import 'package:mangayomi/models/book_annotation.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/local_books/book_chapters.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/local_sync.dart';
import 'package:mangayomi/services/local_books/scan_books.dart';
import 'package:mangayomi/services/local_books/scan_rules.dart';
import 'package:mangayomi/services/local_books/scan_run.dart';

Future<bool> saveRows(
  ScanRun run,
  Manga scanned,
  List<Chapter> chapters, {
  required bool saveTitle,
  Manga? before,
  Map<int, ChapterPlace> removed = const {},
}) {
  return chapterRepository.writeTransactionAsync(() async {
    var title = scanned;
    var titleChanged = false;
    if (isStoredId(scanned.id)) {
      final stored = await mangaRepository.findByIdAsync(scanned.id!);
      if (stored == null) return false;
      titleChanged = titleSyncedFieldsChanged(before ?? stored, scanned);
      _giveScanned(stored, scanned, before ?? stored);
      title = stored;
    } else if (await mangaRepository.findLocalByLink(
          scanned.link!,
          scanned.itemType,
        ) !=
        null) {
      run.syncedMeanwhile = true;
      return false;
    }
    final now = title.favorite == true
        ? DateTime.now().millisecondsSinceEpoch
        : null;
    final stored = {
      for (final c in await chapterRepository.findAllByIdsAsync([
        for (final c in chapters)
          if (isStoredId(c.id)) c.id!,
      ]))
        ?c?.id: ?c,
    };
    final rows = _freshChapters(chapters, stored, stampAt: now);
    final handedOn = <int, Chapter>{};
    for (final MapEntry(key: id, value: cover) in removed.entries) {
      final gone = await chapterRepository.findById(id);
      final into = rows.firstWhereOrNull(
        (c) => c.archivePath == cover.path && c.url == cover.url,
      );
      if (gone == null || into == null) continue;
      handedOn[id] = into;
      final notes = mergeAnnotations(into.annotations, gone.annotations);
      final marks = gone.isBookmarked == true && into.isBookmarked != true;
      final read = await historyRepository.findByChapterIdAsync(id) != null;
      final place = read ? gone.position : null;
      if (identical(notes, into.annotations) && !marks && place == null) {
        continue;
      }
      into
        ..annotations = notes
        ..isBookmarked = into.isBookmarked == true || marks
        ..position = place ?? into.position
        ..updatedAt = now ?? into.updatedAt;
    }
    if (saveTitle) {
      if (now != null && titleChanged) title.updatedAt = now;
      await mangaRepository.putAsync(title);
    }
    for (final chap in rows) {
      chap
        ..mangaId = title.id
        ..manga.value = title;
    }
    await chapterRepository.putAllAsync(rows);
    for (final chap in rows) {
      await chap.manga.save();
    }
    for (final MapEntry(key: id, value: into) in handedOn.entries) {
      await historyRepository.moveChapterAsync(id, into);
    }
    return true;
  });
}

void _giveScanned(Manga row, Manga scanned, Manga before) {
  T changed<T>(T Function(Manga title) of) => of(
    const DeepCollectionEquality().equals(of(scanned), of(before))
        ? row
        : scanned,
  );
  row
    ..name = changed((t) => t.name)
    ..author = changed((t) => t.author)
    ..artist = changed((t) => t.artist)
    ..description = changed((t) => t.description)
    ..genre = changed((t) => t.genre)
    ..status = changed((t) => t.status)
    ..customCoverImage = changed((t) => t.customCoverImage)
    ..coverStamp = changed((t) => t.coverStamp)
    ..link = changed((t) => t.link)
    ..lastUpdate = changed((t) => t.lastUpdate);
}

List<Chapter> _freshChapters(
  List<Chapter> scanned,
  Map<int, Chapter> stored, {
  int? stampAt,
}) => [
  for (final c in scanned)
    if (!isStoredId(c.id))
      c..updatedAt = stampAt ?? c.updatedAt
    else if (stored[c.id] case final row?)
      row
        ..updatedAt = stampAt != null && chapterSyncedFieldsChanged(row, c)
            ? stampAt
            : row.updatedAt
        ..archivePath = c.archivePath
        ..fileStamp = c.fileStamp
        ..name = c.name
        ..number = c.number
        ..duration = (row.duration ?? '').isEmpty ? c.duration : row.duration
        ..depth = c.depth
        ..dateUpload = c.dateUpload,
];

Future<void> numberBookFilesAsOne(
  Manga manga,
  List<LocalFolder> localFolders,
) async {
  final rows = chapterRepository
      .getAllByMangaId(manga.id)
      .where((c) => (c.archivePath ?? '').isNotEmpty)
      .toList();
  final numbers = renumberAcrossFiles([
    for (final c in rows)
      (
        id: c.id!,
        file: localVirtualPathFromStoredPath(c.archivePath, localFolders),
        number: c.number,
      ),
  ]);
  if (numbers.isEmpty) return;
  await chapterRepository.putAll([
    for (final c in rows)
      if (numbers[c.id] case final n?) c..number = n,
  ]);
}
