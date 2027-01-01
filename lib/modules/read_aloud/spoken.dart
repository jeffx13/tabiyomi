import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/book_reader/section_text.dart';
import 'package:mangayomi/modules/read_aloud/sentences.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';
import 'package:mangayomi/services/reader/locked_chapters.dart';

class SpokenBook {
  const SpokenBook({
    required this.manga,
    required this.web,
    required this.rows,
    required this.sectionIds,
    required this.linear,
    required this.starts,
    required this.language,
    required this.incognito,
    required this.textOf,
  });

  final Manga manga;

  final bool web;

  final List<Chapter> rows;
  final List<String> sectionIds;

  final List<bool> linear;

  final List<double> starts;

  final String language;

  final bool incognito;

  final Future<String?> Function(int section) textOf;

  int? after(int section) => switch (_next(section)) {
    final next? when lockOf(rows[next]) == null => next,
    _ => null,
  };

  Chapter? lockedAfter(int section) => switch (_next(section)) {
    final next? when lockOf(rows[next]) != null => rows[next],
    _ => null,
  };

  int? _next(int section) {
    for (var i = section + 1; i < rows.length; i++) {
      if (linear[i]) return i;
    }
    return null;
  }

  bool get unnamed => rows.every((r) => r.id == rows.first.id);

  int? chapterAfter(int section) {
    final whole = unnamed;
    for (var i = after(section); i != null; i = after(i)) {
      if (whole || rows[i].id != rows[section].id) return i;
    }
    return null;
  }

  int chaptersBetween(int from, int to) {
    if (to < from) return -chaptersBetween(to, from);
    var passed = 0;
    for (int? i = chapterAfter(from); i != null && i <= to; passed++) {
      i = chapterAfter(i);
    }
    return passed;
  }
}

class Spoken {
  const Spoken(
    this.book,
    this.section,
    this.text, {
    required this.language,
    this.open = false,
  });

  final SpokenBook book;
  final int section;
  final SectionText text;
  final String language;

  final bool open;

  Chapter get row => book.rows[section];

  Map<String, dynamic> placeAt(int paragraph, int offset) {
    final at = text.around(paragraph, offset);
    final share = at.start / text.text.length;
    final from = book.starts[section];
    return {
      'section': book.web ? '' : book.sectionIds[section],
      'at': share,
      'f': from + (book.starts[section + 1] - from) * share,
      'start': at.start,
      'before': at.before,
      'after': at.after,
    };
  }

  SpeechPart part({int paragraph = 0, int offset = 0}) => SpeechPart(
    text.paragraphs,
    index: paragraph,
    offset: offset,
    id: this,
    scope: book.web
        ? 'chapter ${row.id}'
        : '${row.archivePath} ${book.sectionIds[section]}',
  );

  (double all, double left) toSay(
    int paragraph,
    int offset, {
    int chapters = 1,
  }) {
    final texts = text.paragraphs;
    var whole = 0, before = 0;
    for (final (i, words) in texts.indexed) {
      final length = speechLength(words);
      whole += length;
      if (i < paragraph) before += length;
      if (i == paragraph) before += speechLength(words, 0, offset);
    }
    final SpokenBook(:rows, :starts) = book;
    var (first, next) = (section, section + 1);
    if (!book.unnamed) {
      while (first > 0 && rows[first - 1].id == row.id) {
        first--;
      }
      while (next < rows.length && rows[next].id == row.id) {
        next++;
      }
    }
    for (var more = chapters - 1; more > 0 && next < rows.length; more--) {
      next = book.chapterAfter(next) ?? rows.length;
    }
    final share = starts[section + 1] - starts[section];
    final each = share > 0 ? whole / share : 0.0;
    final after = (starts[next] - starts[section + 1]) * each;
    return (
      whole + after + (starts[section] - starts[first]) * each,
      whole - before + after,
    );
  }

  Spoken copyWith({SpokenBook? book, int? section, bool? open}) => Spoken(
    book ?? this.book,
    section ?? this.section,
    text,
    language: language,
    open: open ?? this.open,
  );

  Spoken? within(SpokenBook anew) {
    final same =
        anew.manga.id == book.manga.id &&
        (anew.web || anew.rows.firstOrNull?.archivePath == row.archivePath);
    final at = !same
        ? -1
        : anew.web
        ? anew.rows.indexWhere((r) => r.id == row.id)
        : anew.sectionIds.indexOf(book.sectionIds[section]);
    return at < 0 ? null : copyWith(book: anew, section: at);
  }
}

typedef OpenReader = ({
  void Function(Chapter finished) finish,
  Chapter? Function() shown,
  bool Function() away,
});

typedef VoiceLeft = void Function(Chapter row, Map<String, dynamic> place);
