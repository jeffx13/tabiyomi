import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/skip_times.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/episode_query.dart';
import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/subtitles/cinemeta.dart';
import 'package:mangayomi/services/subtitles/picked_title.dart';
import 'package:mangayomi/utils/whole_file.dart';

typedef _Place = ({
  SkipSeries series,
  List<CinemetaEpisode> episodes,
  int? minutes,
});

typedef _Kept = ({SkipSeries series, int? minutes, List said, bool guessed});

class MarkedTimes {
  MarkedTimes(this.net, {required this.keptIn});

  final ServiceNet net;

  final Directory keptIn;

  static final _places = <Object, Future<_Place?>>{};

  Future<(SkipSeries?, List<SkipSpan>)> of(
    Chapter episode,
    Duration length, {
    SkipSeries? picked,
  }) async {
    final names = [episode.manga.value?.name, episode.name];
    final file = File('${keptIn.path}/episode-${episode.id}.json');
    final kept = await _keptIn(file, names);
    if (kept != null &&
        (picked == null
            ? !kept.guessed || length == Duration.zero
            : picked.imdb == kept.series.imdb)) {
      return (kept.series, _read(kept, length));
    }
    try {
      return await _look(episode, length, picked, file, names);
    } on ServiceFailure catch (failure) {
      if (kept == null || picked != null || !failure.unreached) rethrow;
      return (kept.series, _read(kept, length));
    }
  }

  Future<(SkipSeries?, List<SkipSpan>)> _look(
    Chapter episode,
    Duration length,
    SkipSeries? picked,
    File file,
    List<String?> names,
  ) async {
    final playing = await episodeQueryOf(episode);
    final known = pickedTitleOf(playing);
    final series =
        picked ??
        (known == null
            ? null
            : (imdb: known.imdb, title: known.title, film: known.film));
    final asked = known != null && known.imdb == series?.imdb
        ? known.episode
        : playing;
    final number = asked.episode;
    if (number == null && !(series?.film ?? asked.film)) {
      return (picked, const <SkipSpan>[]);
    }
    final guessed = series == null && length == Duration.zero;
    final key = (playing.seriesId, asked.season, series?.imdb, guessed);
    Future<_Place?> find() => _placeOf(asked, length, series);
    final shared = _places[key];
    var place =
        await (shared ??
            (_places[key] = find()
                .then((place) {
                  if (place == null) _places.remove(key);
                  return place;
                })
                .onError<Object>((error, stack) {
                  _places.remove(key);
                  Error.throwWithStackTrace(error, stack);
                })));
    if (place == null && shared != null) place = await find();
    if (place == null) return (null, const <SkipSpan>[]);
    final (said, :whole) = await _ask(
      place.series.imdb,
      place.series.film ? null : _in(place.episodes, asked.season, number ?? 1),
      length,
    );
    if (whole && _saysAnything(said)) {
      try {
        await file.writeWholeString(
          jsonEncode({
            'of': names,
            'imdb': place.series.imdb,
            'title': place.series.title,
            'film': place.series.film,
            'minutes': place.minutes,
            'said': said,
            if (guessed) 'guessed': true,
          }),
        );
      } on FileSystemException catch (_) {}
    }
    return (
      place.series,
      _read((
        series: place.series,
        minutes: place.minutes,
        said: said,
        guessed: guessed,
      ), length),
    );
  }

  static List<SkipSpan> _read(_Kept kept, Duration length) => readMarkedTimes(
    kept.said[0],
    kept.said[1],
    length,
    film: kept.series.film && kept.minutes != null
        ? Duration(minutes: kept.minutes!)
        : null,
  );

  Future<_Place?> _placeOf(
    EpisodeQuery asked,
    Duration length,
    SkipSeries? known,
  ) async {
    if (known != null) {
      final (:episodes, drawn: _, :minutes) = await Cinemeta(net)
          .about(known.imdb, film: known.film);
      return (series: known, episodes: episodes, minutes: minutes);
    }
    if (asked.film) return _filmOf(asked, length);
    final film = asked.alone ? await _filmOf(asked, length) : null;
    if (film != null && _off(film.minutes, length) <= _same) return film;
    return await _seriesOf(asked, length) ?? film;
  }

  static const _same = 0.05, _cut = 0.35;
  static double _off(int? minutes, Duration length) =>
      length <= Duration.zero || minutes == null
      ? _cut
      : (length.inSeconds / 60 / minutes - 1).abs();

  Future<_Place?> _filmOf(EpisodeQuery asked, Duration length) async {
    final cinemeta = Cinemeta(net);
    final some = (await cinemeta.search(
      asked.title,
      film: true,
    )).take(5).toList();
    final all = await Future.wait([
      for (final title in some) cinemeta.about(title.imdb, film: true),
    ]);
    for (final near in const [_same, _cut]) {
      for (final (i, (episodes: _, :drawn, :minutes)) in all.indexed) {
        if (_off(minutes, length) > near || (asked.isAnime ?? drawn) != drawn) {
          continue;
        }
        return (
          series: (imdb: some[i].imdb, title: some[i].label, film: true),
          episodes: const <CinemetaEpisode>[],
          minutes: minutes,
        );
      }
    }
    return null;
  }

  Future<_Place?> _seriesOf(EpisodeQuery asked, Duration length) async {
    final cinemeta = Cinemeta(net);
    final listed = chapterRepository.getAllByMangaId(asked.seriesId).length;
    final found = await cinemeta.search(asked.title, film: false);
    final some = found.take(3).toList();
    final all = await Future.wait([
      for (final title in some) cinemeta.about(title.imdb, film: false),
    ]);
    for (final (i, (:episodes, :drawn, :minutes)) in all.indexed) {
      final regular = episodes.where((e) => e.season > 0).length;
      final part = length > Duration.zero && minutes != null
          ? length.inSeconds / 60 / minutes
          : 1.0;
      if (regular < (asked.episode ?? 1) ||
          regular + 5 < listed ||
          part < 0.5 ||
          part > 2 ||
          (asked.isAnime ?? drawn) != drawn) {
        continue;
      }
      return (
        series: (imdb: some[i].imdb, title: some[i].label, film: false),
        episodes: episodes,
        minutes: minutes,
      );
    }
    return null;
  }

  (int, int) _in(List<CinemetaEpisode> episodes, int season, int number) {
    final regular = [
      for (final e in episodes)
        if (e.season > 0) e,
    ];
    if (season == 1 &&
        !regular.any((e) => e.season == 1 && e.episode == number) &&
        number <= regular.length) {
      final at = regular[number - 1];
      return (at.season, at.episode);
    }
    return (season, number);
  }

  Future<(List<Object?>, {bool whole})> _ask(
    String imdb,
    (int, int)? at,
    Duration length,
  ) async {
    final about = {
      'imdb_id': imdb,
      if (at case (final season, final episode)) ...{
        'season': '$season',
        'episode': '$episode',
      },
    };
    ServiceFailure? trouble;
    var answered = false;
    Future<Object?> from(Uri uri) async {
      try {
        final answer = await net.json(uri, absent: const {404});
        answered = true;
        return answer;
      } on ServiceFailure catch (failure) {
        trouble = failure;
        return null;
      }
    }

    final said = await Future.wait([
      from(
        Uri.https('api.theintrodb.org', '/v4/media', {
          ...about,
          if (length > Duration.zero) 'duration_ms': '${length.inMilliseconds}',
        }),
      ),
      at == null
          ? Future<Object?>.value()
          : from(Uri.https('api.introdb.app', '/segments', about)),
    ]);
    if (!answered) throw trouble!;
    return (said, whole: trouble == null);
  }

  static bool _saysAnything(List<Object?> said) => said.any(
    (answer) =>
        answer is Map &&
        ['intro', 'recap', 'credits', 'outro'].any(
          (part) => switch (answer[part]) {
            null => false,
            final List list => list.isNotEmpty,
            _ => true,
          },
        ),
  );

  /// After a backup restore an episode id may be another episode's
  static Future<_Kept?> _keptIn(File file, List<String?> names) async {
    try {
      if (jsonDecode(await file.readAsString())
          case {
                'of': [final name, final episode],
                'imdb': final String imdb,
                'title': final String title,
                'said': final List said,
              } &&
              final kept
          when name == names[0] && episode == names[1]) {
        return (
          series: (imdb: imdb, title: title, film: kept['film'] == true),
          minutes: kept['minutes'] as int?,
          said: said,
          guessed: kept['guessed'] == true,
        );
      }
    } catch (_) {}
    return null;
  }
}
