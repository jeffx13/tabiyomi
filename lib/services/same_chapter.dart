import 'dart:math';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/show_issue.dart';
import 'package:mangayomi/services/show_kind.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

class Listing {
  Listing(
    this.title,
    this._all, {
    required this.kind,
    Iterable<String> genres = const [],
  }) : _film = showKindOf(genres) == ShowKind.film;

  Listing.of(Manga manga, [List<Chapter>? rows])
    : this(
        manga.name ?? '',
        rows ?? chapterRepository.getAllByMangaId(manga.id),
        kind: manga.itemType,
        genres: manga.genre ?? const [],
      );

  final String title;
  final ItemType kind;
  final List<Chapter> _all;
  final bool _film;

  static final _recognition = ChapterRecognition();

  bool get _video => kind == ItemType.anime;

  late final rows = [
    for (final c in _all)
      if (!_video ||
          !(c.isTrailer ?? false) &&
              !ChapterRecognition.namesTrailer(
                title,
                c.name ?? '',
                c.scanlator ?? '',
              ))
        c,
  ];

  bool get _isFilm => _video && (rows.length == 1 || _film && rows.length <= 4);

  ShowIssue? _issueOf(Chapter row) => _video && ShowIssue.names(row.name ?? '')
      ? ShowIssue.read(row.name!, show: title)
      : null;

  bool isIssue(Chapter row) => _issueOf(row) != null;

  (int, double)? _placeOf(Chapter row) {
    if ((row.isExtra ?? false) ||
        ChapterRecognition.namesSpecial(title, row.name ?? '')) {
      return null;
    }
    final (season, number) = _recognition.seasonAndNumberOf(title, row);
    return number == null ? null : (_video ? season : 0, number);
  }

  late final _issues = {for (final row in rows) row: ?_issueOf(row)};
  late final _places = {for (final row in rows) row: ?_placeOf(row)};
  late final _latest = _places.values.fold(0, (last, at) => max(last, at.$1));

  List<Chapter> same(Chapter other, Listing from) {
    final issue = from._issueOf(other);
    if (issue != null) {
      final said = [
        for (final MapEntry(key: row, value: at) in _issues.entries)
          if (at.isAlso(issue)) row,
      ];
      if (said.isNotEmpty || !issue.whole) return _certain(said);
    }
    final place = from._placeOf(other);
    if (place != null) {
      final (season, number) = place;
      final numbered = [
        for (final MapEntry(key: row, value: (s, n)) in _places.entries)
          if (n == number &&
              (s == season ||
                  (s == 0 && _latest == 0) ||
                  (season == 0 && s == _latest)) &&
              (issue == null
                  ? _issues[row]?.whole ?? true
                  : _issues[row] == null))
            row,
      ];
      if (numbered.isNotEmpty) return _certain(numbered);
    }
    final name = ChapterRecognition.plainName(other.name ?? '');
    final called = [
      if (name.isNotEmpty)
        for (final row in rows)
          if (ChapterRecognition.plainName(row.name ?? '') == name) row,
    ];
    if (called.isNotEmpty) return _certain(called);
    return _isFilm && from._isFilm && (place == null || _places.isEmpty)
        ? rows
        : const [];
  }

  static List<Chapter> _certain(List<Chapter> found) =>
      found.map((c) => c.scanlator ?? '').toSet().length == found.length
      ? found
      : const [];
}

({Manga title, List<Chapter> rows})? librarysOwn(
  Chapter chapter, {
  bool beside = false,
}) {
  final own = chapter.manga.value;
  if (own == null) return null;
  // Read again, an open player's copy of the title is stale
  final opened = mangaRepository.findById(own.id!) ?? own;
  final library = beside && opened.standsFor != null
      ? mangaRepository.findById(opened.standsFor!)
      : mangaRepository.stoodFor(opened);
  if (library == null) return null;
  final rows = Listing.of(library).same(chapter, Listing.of(opened));
  for (final row in rows) {
    row.manga.value = library;
  }
  return (title: library, rows: rows);
}
