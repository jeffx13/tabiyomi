import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/migration/services/mass_migration_match.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/releases/release_history.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

typedef ChapterPlace = ({int season, double number});

ChapterPlace? placeOf(Manga manga, Chapter chapter) {
  final (season, number) = ChapterRecognition().seasonAndNumberOf(
    manga.name ?? '',
    chapter,
  );
  return number == null || number >= ChapterRecognition.largestChapterNumber
      ? null
      : (season: season, number: number);
}

class SourceChapters {
  const SourceChapters({
    required this.count,
    required this.newest,
    required this.has,
    required this.ranges,
  });

  final int count;

  final int? newest;

  final bool has;

  final List<(int, int)> ranges;
}

SourceChapters readSourceChapters(
  String title,
  List<({String name, String badge, String? date, double? number})> list,
  ChapterPlace? place,
) {
  final recognition = ChapterRecognition();
  final rows = [
    for (final row in list)
      if (!ChapterRecognition.namesTrailer(title, row.name, row.badge)) row,
  ];
  final fetched = fetchedDates(rows.map((r) => r.date));
  final newest = [
    for (final row in rows)
      if (!fetched.contains(row.date)) ?int.tryParse(row.date ?? ''),
  ].where((date) => date > 0).maxOrNull;
  final read = [
    for (final row in rows)
      if (!ChapterRecognition.namesSpecial(title, row.name))
        row.number != null
            ? (0, row.number)
            : recognition.rawSeasonAndNumber(title, row.name),
  ];
  final latest = read.fold(0, (most, r) => r.$1 > most ? r.$1 : most);
  final numbers = {
    for (final (_, number) in read)
      if (number != null &&
          number < ChapterRecognition.largestChapterNumber &&
          number >= 0)
        number.truncate(),
  }.sorted((a, b) => a - b);
  final ranges = <(int, int)>[];
  for (final number in numbers) {
    if (ranges.isNotEmpty && number == ranges.last.$2 + 1) {
      ranges.last = (ranges.last.$1, number);
    } else {
      ranges.add((number, number));
    }
  }
  return SourceChapters(
    count: rows.length,
    newest: newest,
    ranges: ranges,
    has:
        place == null ||
        read.any(
          (r) =>
              r.$2 == place.number &&
              (r.$1 == place.season ||
                  r.$1 == 0 ||
                  place.season == 0 && r.$1 == latest),
        ),
  );
}

class SourceMatch {
  const SourceMatch({
    required this.source,
    required this.title,
    required this.results,
    required this.score,
    this.query,
    this.detail,
    this.chapters,
    this.picked,
  });

  final Source source;

  final String? query;

  final MManga title;
  final List<MManga> results;
  final double score;

  final MManga? detail;
  final SourceChapters? chapters;

  final Manga? picked;

  bool get sure => score >= massMigrationPreselectScore;

  Future<Manga> store() => storeFound(source, title);
}

Future<Manga> storeFound(Source source, MManga title) =>
    mangaRepository.findOrCreate(
      Manga(
        imageUrl: title.imageUrl,
        name: title.name!.trim(),
        genre: title.genre?.map((e) => e.toString()).toList() ?? [],
        author: title.author ?? '',
        status: title.status ?? Status.unknown,
        description: title.description ?? '',
        link: title.link,
        source: source.name,
        lang: source.lang,
        lastUpdate: 0,
        itemType: source.itemType,
        artist: title.artist ?? '',
        sourceId: source.id,
      ),
      lang: source.lang!,
    );

List<Source> otherSourcesOf(WidgetRef ref, Manga manga) {
  final adult = ref.read(showNSFWStateProvider);
  return [
    for (final source in sourceRepository.getUsableByItemType(manga.itemType))
      if (source.lang == manga.lang &&
          source.id != manga.sourceId &&
          source.name != manga.source &&
          (adult || !(source.isNsfw ?? false)) &&
          !(source.isLocal ?? false))
        source,
  ];
}

Future<List<Chapter>> chaptersNow(WidgetRef ref, int mangaId) async {
  await ref.read(
    updateMangaDetailProvider(
      mangaId: mangaId,
      isInit: false,
      showToast: false,
    ).future,
  );
  return chapterRepository.getAllByMangaId(mangaId);
}

int compareSourceMatches(SourceMatch a, SourceMatch b) {
  final (x, y) = (a.chapters, b.chapters);
  int by(int Function(SourceChapters) of) =>
      (y == null ? 0 : of(y)) - (x == null ? 0 : of(x));
  for (final difference in [
    by((c) => c.has && c.count > 0 ? 1 : 0),
    by((c) => c.count),
    by((c) => c.newest ?? 0),
    b.score.compareTo(a.score),
  ]) {
    if (difference != 0) return difference;
  }
  return 0;
}

class SourceMatches extends ChangeNotifier {
  SourceMatches({
    required this.ref,
    required this.manga,
    required this.sources,
    this.place,
    this.atOnce = 3,
  });

  final WidgetRef ref;
  final Manga manga;
  final List<Source> sources;

  final ChapterPlace? place;
  final int atOnce;

  final found = <SourceMatch>[];
  final searching = <Source>[];
  final nothing = <Source>[];
  final failed = <(Source, Object)>[];

  String? _typed;
  var _round = 0;
  var _running = 0;
  final _waiting = <Source>[];

  void search({String? typed}) {
    _typed = typed;
    _round++;
    found.clear();
    nothing.clear();
    failed.clear();
    _waiting
      ..clear()
      ..addAll(sources);
    searching
      ..clear()
      ..addAll(sources);
    _running = 0;
    notifyListeners();
    _start();
  }

  void retry(Source source) {
    if (searching.any((s) => s.id == source.id)) return;
    found.removeWhere((match) => match.source.id == source.id);
    nothing.removeWhere((s) => s.id == source.id);
    failed.removeWhere((f) => f.$1.id == source.id);
    searching.add(source);
    _waiting.add(source);
    notifyListeners();
    _start();
  }

  void _start() {
    while (_running < atOnce && _waiting.isNotEmpty) {
      _running++;
      unawaited(_ask(_waiting.removeAt(0), _round));
    }
  }

  Future<void> _ask(Source source, int round) async {
    SourceMatch? match;
    Object? error;
    try {
      match = await _match(source);
    } catch (e) {
      error = e;
    }
    if (round != _round || _disposed) return;
    _running--;
    searching.removeWhere((s) => s.id == source.id);
    if (error != null) {
      failed.add((source, error));
    } else if (match == null) {
      nothing.add(source);
    } else {
      found.add(match);
    }
    notifyListeners();
    _start();
  }

  Future<SourceMatch?> _match(Source source) async {
    final typed = _typed;
    bool own(String? link) => source.id == manga.sourceId && link == manga.link;
    final (search, kept) = await (
      AsyncValue.guard(
        () => findBestMassMigrationMatch(
          ref: ref,
          manga: manga,
          destinationSource: source,
          typed: typed,
        ),
      ),
      typed == null ? _keptAt(source, but: own) : Future.value(null),
    ).wait;
    if (kept == null) {
      if (search case AsyncError(:final error, :final stackTrace)) {
        Error.throwWithStackTrace(error, stackTrace);
      }
    }
    final candidates = [
      for (final title in search.value?.candidates ?? const <MManga>[])
        if (!own(title.link)) title,
    ];
    final byName = candidates.firstOrNull;
    final score = byName == null
        ? 0.0
        : scoreMassMigrationCandidate(
            manga: manga,
            candidate: byName,
            trackTitles: [...massMigrationTrackTitles(manga), ?typed],
          );
    final sure = score >= massMigrationPreselectScore;
    final title = kept == null
        ? byName
        : MManga(
            name: kept.title.name,
            link: kept.title.link,
            imageUrl: kept.title.imageUrl,
            genre: kept.title.genre,
          );
    if (title == null) return null;
    final detail =
        kept?.detail ??
        (sure && !_disposed ? await _detailOf(source, title.link!) : null);
    return SourceMatch(
      source: source,
      query: search.value?.usedQuery,
      title: title,
      results: [
        title,
        for (final other in candidates)
          if (other.link != title.link) other,
      ],
      score: kept == null ? score : 100,
      picked: sure && byName!.link == title.link ? null : kept?.title,
      detail: detail,
      chapters: detail == null
          ? null
          : readSourceChapters(manga.name ?? title.name ?? '', [
              for (final c in detail.chapters ?? const [])
                (
                  name: c.name ?? '',
                  badge: c.scanlator ?? '',
                  date: c.dateUpload,
                  number: c.number,
                ),
            ], place),
    );
  }

  Future<MManga> _detailOf(Source source, String url) =>
      ref.read(getDetailProvider(url: url, source: source).future);

  Future<({Manga title, MManga detail})?> _keptAt(
    Source source, {
    required bool Function(String? link) but,
  }) async {
    final title = await mangaRepository.standingAt(manga.id!, source);
    final link = title?.link;
    if (link == null || but(link)) return null;
    try {
      return (title: title!, detail: await _detailOf(source, link));
    } catch (_) {
      return null;
    }
  }

  var _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
