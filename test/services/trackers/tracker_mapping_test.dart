import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/services/trackers/anilist_values.dart';
import 'package:mangayomi/services/trackers/kitsu.dart';
import 'package:mangayomi/services/trackers/simkl.dart';
import 'package:mangayomi/services/trackers/tracker_cover.dart';

void main() {
  test('an AniList date round-trips; none is 0, never 1970', () {
    int read(Map<String, dynamic> entry) =>
        parseAnilistDate(entry, 'startedAt');
    final ms = read({
      'startedAt': {'year': 2024, 'month': 3, 'day': 9},
    });
    expect(anilistFuzzyDate(ms), {'year': 2024, 'month': 3, 'day': 9});
    expect(read({}), 0);
    expect(
      read({
        'startedAt': {'year': null, 'month': null, 'day': null},
      }),
      0,
    );
    for (final none in [null, 0, DateTime(1970).millisecondsSinceEpoch]) {
      expect(anilistFuzzyDate(none), {
        'year': null,
        'month': null,
        'day': null,
      }, reason: '$none');
    }
  });

  test('AniList and Kitsu averages are out of ten, and none is null', () {
    expect(anilistAverageOutOfTen(82), 8.2);
    expect(anilistAverageOutOfTen(null), isNull);
    expect(kitsuRatingOutOfTen('79.5'), 7.95);
    expect(kitsuRatingOutOfTen(60), 6.0);
    expect(kitsuRatingOutOfTen(null), isNull);
  });

  test('a score badge shows one decimal and nothing for no score', () {
    expect(TrackSearch(score: 8.25).scoreLabel, '8.3');
    expect(TrackSearch(score: 0).scoreLabel, isNull);
    expect(TrackSearch().scoreLabel, isNull);
  });

  test('a Trakt cover is its poster before its fanart, with the scheme Trakt '
      'leaves off', () {
    for (final (images, url) in [
      (
        {
          'fanart': ['media.trakt.tv/f.jpg'],
          'poster': ['media.trakt.tv/p.jpg'],
        },
        'https://media.trakt.tv/p.jpg',
      ),
      (
        {
          'fanart': ['media.trakt.tv/f.jpg'],
          'poster': <String>[],
        },
        'https://media.trakt.tv/f.jpg',
      ),
      (
        {
          'poster': ['http://x/p.jpg'],
        },
        'http://x/p.jpg',
      ),
      (const <String, Object>{}, ''),
    ]) {
      expect(traktCoverUrl({'images': images}), url);
    }
    expect(traktCoverUrl(const {}), '');
  });

  test('Simkl gets episodes 1 through the progress, none without any', () {
    expect(simklEpisodes(null), isEmpty);
    expect(simklEpisodes(0), isEmpty);
    expect(simklEpisodes(2), {
      'episodes': [
        {'number': 1},
        {'number': 2},
      ],
    });
  });
}
