library;

import 'package:collection/collection.dart';
import 'package:mangayomi/services/local_books/epub_structure.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:path/path.dart' as p;

typedef BookRow = ({int id, String url});

class BookRowsPlan {
  const BookRowsPlan(this.rows, this.removed);

  final List<({int? id, EpubChapterRow chapter, int number})> rows;

  final Map<int, String> removed;
}

BookRowsPlan planBookRows(EpubStructure book, List<BookRow> existing) {
  final chapters = book.chapterRows;
  if (chapters.isEmpty) return const BookRowsPlan([], {});
  final byUrl = <String, int>{};
  final extra = <BookRow>[];
  for (final row in existing) {
    if (byUrl.containsKey(row.url) || !chapters.any((c) => c.id == row.url)) {
      extra.add(row);
    } else {
      byUrl[row.url] = row.id;
    }
  }
  return BookRowsPlan(
    [
      for (final (i, c) in chapters.indexed)
        (id: byUrl[c.id], chapter: c, number: i + 1),
    ],
    {for (final row in extra) row.id: coveringChapter(book, row.url)!},
  );
}

String? coveringChapter(EpubStructure book, String sectionId) {
  final chapters = book.chapterRows;
  if (chapters.isEmpty) return null;
  final place = {for (final (i, s) in book.spine.indexed) s.id: i};
  final at = place[sectionId];
  if (at == null) return chapters.first.id;
  return chapters.lastWhereOrNull((c) => (place[c.id] ?? 0) <= at)?.id ??
      chapters.first.id;
}

List<String> chapterSections(
  List<String> spine,
  String url,
  Set<String> chapterUrls,
) {
  final start = spine.indexOf(url);
  if (start < 0) return [url];
  var end = start + 1;
  while (end < spine.length && !chapterUrls.contains(spine[end])) {
    end++;
  }
  return spine.sublist(start, end);
}

Map<int, double> renumberAcrossFiles(
  List<({int id, String file, double? number})> rows,
) {
  final files = rows.map((r) => r.file).toSet().toList()
    ..sort(compareFileNames.compareBy(p.basename).then(compareFileNames));
  if (files.length < 2) return const {};
  final ordered = [
    for (final file in files)
      ...rows
          .where((r) => r.file == file)
          .sorted((a, b) => (a.number ?? 0).compareTo(b.number ?? 0)),
  ];
  return {
    for (final (i, r) in ordered.indexed)
      if (r.number != i + 1) r.id: (i + 1).toDouble(),
  };
}
