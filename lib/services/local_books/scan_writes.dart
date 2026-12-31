import 'package:collection/collection.dart';
import 'package:mangayomi/models/book_annotation.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';
import 'package:mangayomi/services/local_books/book_chapters.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/local_identity.dart';
import 'package:mangayomi/services/local_books/local_sync.dart';
import 'package:mangayomi/services/local_books/scan_books.dart';
import 'package:mangayomi/services/local_books/scan_rules.dart';
import 'package:mangayomi/services/local_books/scan_run.dart';
import 'package:mangayomi/services/local_books/txt_book.dart';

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
    String? linkWas;
    if (isStoredId(scanned.id)) {
      final stored = await mangaRepository.findByIdAsync(scanned.id!);
      if (stored == null) return false;
      linkWas = stored.link;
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
    // Run before the scan overwrites the rows
    final moves = [
      for (final c in chapters)
        if (stored[c.id] case final row?)
          if (row.archivePath != c.archivePath || _sectionsOn(row, c) != 0)
            (
              path: row.archivePath ?? '',
              url: row.url ?? '',
              toPath: c.archivePath ?? '',
              toUrl: _sectionsOn(row, c) == 0 ? row.url ?? '' : c.url ?? '',
            ),
    ];
    if (linkWas != null) {
      await _followWords(title, linkWas, moves);
    }
    final rows = _freshChapters(chapters, stored, stampAt: now);
    final handedOn = <int, Chapter>{};
    for (final MapEntry(key: id, value: cover) in removed.entries) {
      final gone = await chapterRepository.findById(id);
      final into = rows.firstWhereOrNull(
        (c) => c.archivePath == cover.path && c.url == cover.url,
      );
      if (gone == null || into == null) continue;
      handedOn[id] = into;
      final by = _sectionsOn(gone, into);
      final notes = mergeAnnotations(
        into.annotations,
        shiftTxtPlaces(gone.annotations, by),
      );
      final marks = gone.isBookmarked == true && into.isBookmarked != true;
      final read = await historyRepository.findByChapterIdAsync(id) != null;
      final place = read ? shiftTxtPlaces(gone.position, by) : null;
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

typedef _Move = ({String path, String url, String toPath, String toUrl});

Future<void> _followWords(Manga title, String from, List<_Move> moved) async {
  final to = title.link ?? '';
  final key = relativeKey(from);
  final renamed = key != relativeKey(to);
  if (key.isEmpty || (!renamed && moved.isEmpty)) return;
  final changed = <VocabularyWord>[];
  for (final word in await vocabularyRepository.findLocalAsync()) {
    final link = word.link ?? '';
    if (relativeKey(link) != key ||
        link != from &&
            await mangaRepository.findLocalByLink(link, title.itemType) !=
                null) {
      continue;
    }
    final file = relativeKey(word.archivePath ?? '');
    final ofFile = moved.where((m) => relativeKey(m.path) == file);
    final move = ofFile.where((m) => m.url == word.chapterUrl).firstOrNull;
    final path = (move ?? ofFile.firstOrNull)?.toPath;
    final elsewhere = path != null && relativeKey(path) != file;
    final sections = move == null
        ? 0
        : (txtSectionNumber(move.toUrl) ?? 0) -
              (txtSectionNumber(move.url) ?? 0);
    if (!renamed && !elsewhere && sections == 0) continue;
    if (renamed) word.link = to;
    if (elsewhere) word.archivePath = path;
    if (sections != 0) {
      word
        ..chapterUrl = move!.toUrl
        ..cfi = shiftTxtCfi(word.cfi, sections);
    }
    if (renamed || elsewhere) {
      word.updatedAt = DateTime.now().millisecondsSinceEpoch;
    }
    changed.add(word);
  }
  await vocabularyRepository.putAllAsync(changed);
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

int _sectionsOn(Chapter row, Chapter scanned) {
  if (!isTxtPath(scanned.archivePath)) return 0;
  final from = txtSectionNumber(row.url), to = txtSectionNumber(scanned.url);
  return from == null || to == null ? 0 : to - from;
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
      _moved(row, _sectionsOn(row, c), c.url)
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

Chapter _moved(Chapter row, int by, String? url) => by == 0
    ? row
    : (row
        ..url = url
        ..position = shiftTxtPlaces(row.position, by)
        ..annotations = shiftTxtPlaces(row.annotations, by));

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
