import 'dart:math';

import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/utils/chapter_order.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

class BookNumbers {
  BookNumbers._(this._book, this.first, this.last, this._season);

  static BookNumbers? of(OpenBook book, {int section = 0}) {
    if (!book.web) return null;
    double? first, last;
    for (var i = 0; i < book.rows.length; i++) {
      final number = numberOf(book, i);
      if (number == null) continue;
      first = min(number, first ?? number);
      last = max(number, last ?? number);
    }
    if (first == null) return null;
    final title = book.manga.name ?? '';
    final here = book.rows[section.clamp(0, book.rows.length - 1)];
    final season = seasonAmong(
      seasonsOf(title, book.rows),
      ChapterRecognition().seasonAndNumberOf(title, here).$1,
    );
    return BookNumbers._(book, first, last!, season);
  }

  static double? numberOf(OpenBook book, int row) {
    final chapter = book.rows.elementAtOrNull(row);
    if (chapter == null) return null;
    final number = ChapterRecognition()
        .seasonAndNumberOf(book.manga.name ?? '', chapter)
        .$2;
    return number == null || number >= ChapterRecognition.largestChapterNumber
        ? null
        : number;
  }

  static String shownFor(OpenBook book, int? row) {
    if (row == null || row < 0 || row >= book.rows.length) return '';
    if (numberOf(book, row) case final number?) return figure(number);
    final numbered = Iterable<int>.generate(book.rows.length)
        .any((i) => numberOf(book, i) != null);
    return numbered ? '' : '${row + 1}';
  }

  static String? lineFor(AppLocalizations l10n, OpenBook book, Map at) {
    final chapters = book.webChapters;
    if (chapters == null) return null;
    final row = (at['index'] as num?)?.toInt();
    final number = shownFor(book, row);
    return number.isEmpty
        ? ''
        : number == '${row! + 1}'
        ? l10n.book_chapter_of(number, '$chapters')
        : l10n.book_chapter_short(number);
  }

  static String figure(double n) => '$n'.replaceFirst(RegExp(r'\.0$'), '');

  final OpenBook _book;
  final double first, last;
  final int? _season;

  int? rowOf(double number) {
    if (number < first || number > last) return null;
    final found = nearestChapter(
      _book.manga.name ?? '',
      _book.rows,
      number,
      season: _season,
    );
    return found == null ? null : _book.rows.indexOf(found.chapter);
  }
}

String chaptersNamed(OpenBook book, List<int> rows) {
  final runs = <(int, int)>[];
  for (final i in rows) {
    if (runs.isNotEmpty && runs.last.$2 == i - 1) {
      runs.last = (runs.last.$1, i);
    } else {
      runs.add((i, i));
    }
  }
  String named(int i) => switch (BookNumbers.numberOf(book, i)) {
    final number? => BookNumbers.figure(number),
    null when book.rowName(i).isNotEmpty => book.rowName(i),
    null => '${i + 1}',
  };
  return [
    for (final (from, to) in runs)
      from == to ? named(from) : '${named(from)}–${named(to)}',
  ].join(', ');
}
