import 'package:collection/collection.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/local_books/book_chapters.dart';
import 'package:mangayomi/services/local_books/epub_structure.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/services/local_books/local_identity.dart';
import 'package:mangayomi/services/local_books/scan_report.dart';
import 'package:mangayomi/services/local_books/scan_run.dart';
import 'package:mangayomi/services/local_books/scan_titles.dart';
import 'package:mangayomi/services/local_books/txt_book.dart';
import 'package:mangayomi/utils/manga_cover_actions.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

typedef ChapterPlace = ({String path, String url});

class UnattachedRows {
  UnattachedRows(Iterable<Chapter> stored)
    : _rows = [
        for (final c in stored)
          if ((c.archivePath ?? '').isEmpty) c,
      ];

  final List<Chapter> _rows;

  Chapter? adopt(String name) {
    final named = _rows
        .where((c) => c.name == name && (c.url ?? '').isEmpty)
        .take(2)
        .toList();
    if (named.length != 1) return null;
    _rows.remove(named.single);
    return named.single;
  }

  List<Chapter> takeSections(Set<String> ids) {
    final taken = [
      for (final c in _rows)
        if (ids.contains(c.url)) c,
    ];
    _rows.removeWhere(taken.contains);
    return taken;
  }
}

Future<bool> readBook(
  ScanRun run,
  TitlePlan plan,
  FoundFile file, {
  required String dateUpload,
  required List<Chapter> own,
  required UnattachedRows unattached,
  required List<Chapter> rows,
  required Map<int, ChapterPlace> removed,
}) async {
  final manga = plan.manga;
  final path = file.path;
  final virtualPath = file.virtualPath;
  if (!run.downloads.onDevice(path)) {
    run.unreadable.add(
      UnreadableFile(
        path: virtualPath,
        title: plan.path,
        reason: UnreadableReason.notDownloaded,
      ),
    );
    return false;
  }
  if (!hasSections(path)) {
    final name = p.basenameWithoutExtension(path);
    rows.add(
      (unattached.adopt(name) ?? Chapter(mangaId: manga.id, name: name))
        ..archivePath = virtualPath
        ..fileStamp = file.stamp
        ..dateUpload = dateUpload,
    );
    return true;
  }
  final EpubStructure book;
  if (await run.books.known(path)) {
    run.unreadable.add(run.books.report(path, virtualPath, plan.path));
    return false;
  }
  final read = file.stamp.isNotEmpty ? file.stamp : await stampOf(path);
  try {
    book = await readEpubStructureInIsolate(path);
  } catch (e) {
    AppLogger.log('[local] cannot read the book $path: $e');
    debugPrint('[LocalLibraryScanner] cannot read the book: $e');
    run.books.failed(path, read, e);
    run.unreadable.add(run.books.report(path, virtualPath, plan.path));
    return false;
  }
  run.books.readable(path);

  final cover =
      takeBookCover(
        hasCover: manga.hasOwnCover,
        coverStamp: manga.coverStamp,
        file: virtualPath,
      )
      ? await book.cover?.fitCover()
      : null;
  if (cover != null) {
    manga
      ..customCoverImage = cover
      ..coverStamp = epubCoverTag(virtualPath, file.stamp);
  }
  _takeDetails(
    manga,
    book,
    file: plan.path == virtualPath ? virtualPath : null,
  );
  final sections = {for (final c in book.chapterRows) c.id};
  final synced = unattached.takeSections(sections);
  if (book.chapterRows.isNotEmpty) {
    removed.addAll(
      _followContents(
        book,
        [...own, ...synced],
        manga,
        virtualPath,
        dateUpload,
        file.stamp,
        rows,
      ),
    );
  } else {
    final name = book.title.isEmpty
        ? p.basenameWithoutExtension(path)
        : book.title;
    final reuse = own.where((c) => (c.url ?? '').isEmpty).firstOrNull;
    rows.add(
      (reuse ??
            unattached.adopt(name) ??
            Chapter(mangaId: manga.id, name: name))
        ..name = name
        ..archivePath = virtualPath
        ..fileStamp = file.stamp
        ..dateUpload = dateUpload
        ..downloadSize = null,
    );
  }
  return true;
}

Map<int, ChapterPlace> _followContents(
  EpubStructure book,
  List<Chapter> existing,
  Manga manga,
  String archivePath,
  String dateUpload,
  String stamp,
  List<Chapter> save,
) {
  final byId = {for (final c in existing) c.id!: c};
  final plan = planBookRows(
    book,
    isTxtPath(archivePath)
        ? _byName(book, existing)
        : [for (final c in existing) (id: c.id!, url: c.url ?? '')],
  );
  for (final row in plan.rows) {
    final chapter =
        byId[row.id] ??
        Chapter(
          mangaId: manga.id,
          name: row.chapter.name,
          archivePath: archivePath,
          url: row.chapter.id,
          downloadSize: null,
        );
    save.add(
      chapter
        ..url = row.chapter.id
        ..archivePath = archivePath
        ..fileStamp = stamp
        ..dateUpload = dateUpload
        ..name = row.chapter.name
        ..number = row.number.toDouble()
        ..depth = row.chapter.depth
        ..manga.value = manga,
    );
  }
  return {
    for (final MapEntry(key: id, value: url) in plan.removed.entries)
      id: (path: archivePath, url: url),
  };
}

List<BookRow> _byName(EpubStructure book, List<Chapter> existing) {
  int at(Chapter c) => txtSectionNumber(c.url) ?? 0;
  final old = [...existing]..sort((a, b) => at(a).compareTo(at(b)));
  final rows = groupBy(old, (c) => c.name);
  final named = <int, String>{};
  for (final MapEntry(key: name, value: chapters) in groupBy(
    book.chapterRows,
    (c) => c.name,
  ).entries) {
    final own = rows[name] ?? const [];
    if (own.length != chapters.length) continue;
    for (final (i, chapter) in chapters.indexed) {
      named[own[i].id!] = chapter.id;
    }
  }
  int movedBy(Chapter c) => (txtSectionNumber(named[c.id]) ?? 0) - at(c);
  final known = old.where((c) => named.containsKey(c.id));
  var by = known.isEmpty ? 0 : movedBy(known.first);
  final renamed = <BookRow>[];
  for (final c in old) {
    if (named.containsKey(c.id)) {
      by = movedBy(c);
    } else {
      renamed.add((id: c.id!, url: txtSectionId(at(c) + by)));
    }
  }
  return [
    for (final MapEntry(key: id, value: url) in named.entries)
      (id: id, url: url),
    ...renamed,
  ];
}

void _takeDetails(Manga manga, EpubStructure book, {String? file}) {
  final author = book.authors.join(', ');
  if ((manga.author ?? '').isEmpty && author.isNotEmpty) {
    manga.author = author;
  }
  if ((manga.description ?? '').isEmpty && book.description.isNotEmpty) {
    manga.description = book.description;
  }
  if (file != null &&
      manga.name == p.basenameWithoutExtension(file) &&
      book.title.isNotEmpty &&
      book.title != 'Untitled') {
    manga.name = book.title;
  }
}
