import 'dart:math';

import 'package:collection/collection.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/listed_season.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

bool countsAllSeasons(Track track) =>
    track.syncId == TrackerProviders.trakt.syncId ||
    track.syncId == TrackerProviders.local.syncId ||
    (track.syncId == TrackerProviders.simkl.syncId &&
        (track.trackingUrl?.startsWith('https://simkl.com/tv/') ?? false));

typedef _Listed = ({int first, int last, int from});

class TitleSeasons {
  TitleSeasons.of(this._manga, {List<ListedSeason>? listed}) : _given = listed;

  late final ({
    Map<int, ({_Listed listed, int before})> seasons,
    _Listed whole,
    int unmarked,
  })
  _counted = _count();

  Map<int, ({_Listed listed, int before})> get _seasons => _counted.seasons;

  _Listed get _whole => _counted.whole;

  ({
    Map<int, ({_Listed listed, int before})> seasons,
    _Listed whole,
    int unmarked,
  })
  _count() {
    var whole = (first: 1, last: 0, from: 0);
    var unmarked = 0;
    if (_manga.itemType != ItemType.anime) {
      return (seasons: const {}, whole: whole, unmarked: unmarked);
    }
    final ranges = <int, (int first, int last)>{};
    for (final chapter in chapters) {
      if (chapter.isExtra ?? false) continue;
      final (season, number) = _named(chapter);
      if (season == _special || number == null || number < 1) continue;
      final at = number.toInt();
      final (first, last) = ranges[season] ?? (at, at);
      ranges[season] = (min(first, at), max(last, at));
    }
    final marked = ranges.keys.where((season) => season > 0).toList()..sort();
    if (marked.isNotEmpty && marked.first > 1 && ranges.containsKey(0)) {
      unmarked = 1;
      ranges[1] = ranges[0]!;
      marked.insert(0, 1);
    }
    if (marked.length < 2) {
      for (final (first, last) in ranges.values) {
        whole = whole.last == 0
            ? (first: first, last: last, from: 0)
            : (
                first: min(first, whole.first),
                last: max(last, whole.last),
                from: 0,
              );
      }
      return (seasons: const {}, whole: whole, unmarked: unmarked);
    }
    final seasons = <int, ({_Listed listed, int before})>{};
    var before = 0, lastNumber = 0;
    for (final season in marked) {
      final (first, last) = ranges[season]!;
      final from = first > lastNumber ? lastNumber : 0;
      seasons[season] = (
        listed: (first: first, last: last, from: from),
        before: before,
      );
      before += last - from;
      lastNumber = last;
    }
    whole = (first: ranges[marked.first]!.$1, last: before, from: 0);
    return (seasons: seasons, whole: whole, unmarked: unmarked);
  }

  final Manga _manga;
  final List<ListedSeason>? _given;
  final _recognition = ChapterRecognition();
  late final List<Chapter> chapters = chapterRepository.getAllByMangaId(
    _manga.id!,
  );

  static const _special = -1;

  Iterable<int> get all => _seasons.keys;

  int? seasonOf(Chapter chapter) {
    final (season, _) = _read(chapter);
    return season > 0 ? season : null;
  }

  late final List<ListedSeason> listed = _given ?? _manga.listedSeasons;

  double? through(Chapter chapter) {
    if (chapter.isExtra ?? false) return null;
    final (season, number) = _read(chapter);
    if (season == _special || number == null || number <= 0) return null;
    if (_seasons.isEmpty) return number;
    final counted = _seasons[season];
    return counted == null
        ? null
        : number + counted.before - counted.listed.from;
  }

  late final Set<int> here = {
    for (final chapter in chapters) ?through(chapter)?.toInt(),
  };

  late final int watched = chapters
      .where((chapter) => chapter.isRead ?? false)
      .fold(0.0, (last, chapter) => max(last, through(chapter) ?? 0))
      .toInt();

  int get placeNow => max(0, listed.placeOf(watched));

  ListedSeason? listedFor(Track row) =>
      listed.firstWhereOrNull((s) => s.isEntry(row.syncId, row.mediaId));

  bool isWatched(int place) {
    var any = false;
    for (final chapter in chapters) {
      final number = through(chapter);
      if (number == null || listed.placeOf(number) != place) continue;
      if (!(chapter.isRead ?? false)) return false;
      any = true;
    }
    return any;
  }

  late final Set<int?> _unnumbered = () {
    final rows = chapters.where((chapter) => !(chapter.isExtra ?? false));
    return rows.any((chapter) => _named(chapter).$2 != null)
        ? const <int?>{}
        : {for (final chapter in rows) chapter.id};
  }();

  double? numberOn(Track row, Chapter chapter) {
    if (listedFor(row) case final entry?) {
      final number = through(chapter);
      return number == null || listed.placeOf(number) != listed.indexOf(entry)
          ? null
          : number - entry.begins + 1;
    }
    if (chapter.isExtra ?? false) return null;
    final total = row.totalChapter ?? 0;
    if (_unnumbered.contains(chapter.id) &&
        (total == 1 ||
            total == 0 &&
                _unnumbered.length == 1 &&
                _manga.itemType == ItemType.anime)) {
      return 1;
    }
    var (season, number) = _read(chapter);
    if (number == null || number <= 0) return null;
    final counted = _seasons[season];
    if (_seasons.isEmpty) {
      if (row.season != null && row.season != season) return null;
    } else if (counted == null) {
      return null;
    } else if (countsAllSeasons(row)) {
      number += counted.before - counted.listed.from;
    } else if ((row.season ?? all.first) != season) {
      return null;
    }
    return number - _start(_listedOn(row), total);
  }

  int recount(Track row, int read, int total) {
    if (listedFor(row) != null) return read;
    final listed = _listedOn(row);
    final number = read + _start(listed, row.totalChapter ?? 0);
    return number < listed.first || number > listed.last
        ? read
        : number - _start(listed, total);
  }

  _Listed _listedOn(Track row) => _seasons.isEmpty || countsAllSeasons(row)
      ? _whole
      : _seasons[row.season ?? all.first]?.listed ?? _whole;

  static int _start(_Listed listed, int total) =>
      total > 0 && listed.last - listed.from > total
      ? listed.first - 1
      : listed.from;

  int readOn(Track row) => chapters
      .where((chapter) => chapter.isRead ?? false)
      .fold(0.0, (read, chapter) => max(read, numberOn(row, chapter) ?? 0))
      .toInt();

  (int, double?) _read(Chapter chapter) {
    final (season, number) = _named(chapter);
    return (season == 0 ? _counted.unmarked : season, number);
  }

  (int, double?) _named(Chapter chapter) {
    final (season, number) = _recognition.seasonAndNumberOf(
      _manga.name ?? '',
      chapter,
    );
    if (season > 0) return (season, number);
    final special = ChapterRecognition.namesSpecial(
      _manga.name ?? '',
      chapter.name ?? '',
    );
    return (special ? _special : 0, number);
  }
}
