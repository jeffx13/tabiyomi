import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/services/trackers/anilist.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';
import 'package:mangayomi/services/trackers/kitsu.dart';
import 'package:mangayomi/services/trackers/myanimelist.dart';
import 'package:mangayomi/services/trackers/simkl.dart';
import 'package:mangayomi/services/trackers/tracker_response.dart';
import 'package:mangayomi/services/trackers/trakt_tv.dart';

import '../../support/trackers.dart';
import '../../support/web_answers.dart';

void _answer(Object Function(http.Request) body) {
  answerWeb((request) async {
    final answer = body(request);
    return answer is http.Response
        ? answer
        : http.Response(jsonEncode(answer), 200);
  });
}

MyAnimeList _mal(ItemType itemType) => MyAnimeList(signedIn(1), itemType);

Anilist _anilist(ItemType itemType) => Anilist(signedIn(2), itemType);

Kitsu _kitsu(ItemType itemType) => Kitsu(signedIn(3), itemType);

Simkl _simkl() => Simkl(signedIn(4), ItemType.anime);

TraktTv _trakt() => TraktTv(signedIn(5), ItemType.anime);

void main() {
  test('looking a title up never adds it to the list', () async {
    final sent = <String>[];
    _answer((request) {
      sent.add('${request.method} ${request.url.path}');
      return request.url.host.contains('simkl')
          ? [
              {'result': false},
            ]
          : {'num_chapters': 9};
    });
    Track track() => Track(mediaId: 4, status: TrackStatus.reading);

    expect(await _mal(ItemType.manga).findLibItem(track(), true), isNull);
    expect(await _simkl().findLibItem(track(), false), isNull);
    expect(sent, ['GET /v2/manga/4', 'POST /sync/watched/']);
  });

  test('a Trakt show is finished only once it is over', () async {
    var status = 'returning series';
    Map<String, Object> play(int season, int number) => {
      'type': 'episode',
      'watched_at': '2026-01-02T00:00:00.000Z',
      'episode': {'season': season, 'number': number},
    };
    _answer((request) {
      if (request.url.path == '/shows/9') {
        return {'status': status, 'aired_episodes': 3};
      }
      return [play(1, 1), play(1, 2), play(1, 3), play(0, 4)];
    });
    Track show() => Track(
      mediaId: 9,
      totalChapter: 3,
      trackingUrl: 'https://trakt.tv/shows/x',
      status: TrackStatus.completed,
      finishedReadingDate: 1,
    );

    final airing = (await _trakt().findLibItem(show(), false))!;
    expect(airing.status, TrackStatus.watching);
    expect(airing.lastChapterRead, 3);
    expect(airing.totalChapter, 0);
    expect(airing.finishedReadingDate, 0);

    status = 'ended';
    final ended = (await _trakt().findLibItem(show(), false))!;
    expect(ended.status, TrackStatus.completed);
    expect(ended.totalChapter, 3);
    expect(
      ended.finishedReadingDate,
      DateTime.utc(2026, 1, 2).millisecondsSinceEpoch,
    );
  });

  test('a novel is searched among novels, a manga without them', () async {
    var aniListQuery = '';
    _answer((request) {
      final url = request.url.toString();
      if (url.contains('myanimelist')) {
        return {
          'data': [
            for (final (id, type) in [(1, 'manga'), (2, 'light_novel')])
              {
                'node': {'id': id, 'title': type, 'media_type': type},
              },
          ],
        };
      }
      if (url.contains('algolia-keys')) {
        return {
          'media': {'key': 'k'},
        };
      }
      if (url.contains('algolia.net')) {
        return {
          'hits': [
            for (final (id, type) in [(1, 'manga'), (2, 'novel')])
              {'id': id, 'canonicalTitle': type, 'subtype': type},
          ],
        };
      }
      aniListQuery = jsonDecode(request.body)['query'] as String;
      return {
        'data': {
          'Page': {'media': []},
        },
      };
    });

    Future<List<int?>> ids(Future<List<dynamic>> found) async => [
      for (final result in await found) result.mediaId as int?,
    ];

    expect(await ids(_mal(ItemType.novel).search('x', true)), [2]);
    expect(await ids(_mal(ItemType.manga).search('x', true)), [1]);
    expect(await ids(_kitsu(ItemType.novel).search('x', true)), [2]);
    expect(await ids(_kitsu(ItemType.manga).search('x', true)), [1]);
    await _anilist(ItemType.novel).search('x', true);
    expect(aniListQuery, contains(' format_in: [NOVEL]'));
    await _anilist(ItemType.manga).search('x', true);
    expect(aniListQuery, contains(' format_not_in: [NOVEL]'));
  });

  test("a refused search says why in the tracker's words", () async {
    String? sent;
    _answer((request) {
      sent = request.url.queryParameters['q'];
      return http.Response(
        '{"message":"invalid q","error":"bad_request"}',
        400,
      );
    });

    await expectLater(
      _mal(ItemType.manga).search('long ' * 30, true),
      throwsA(predicate((e) => '$e' == 'MyAnimeList: invalid q (HTTP 400)')),
    );
    expect(sent, hasLength(64));
    await expectLater(
      _kitsu(ItemType.manga).search('x', true),
      throwsA(predicate((e) => '$e' == 'Kitsu: invalid q (HTTP 400)')),
    );
  });

  test("a tracker's refusal is not read as its list", () async {
    Future<Object?> failure(Future<Object?> Function() call) async {
      try {
        await call();
        return null;
      } catch (e) {
        return e;
      }
    }

    _answer((request) {
      if (request.method == 'POST') return http.Response('{}', 422);
      return request.url.path.endsWith('library-entries')
          ? {'data': []}
          : http.Response('{"errors":[{"title":"Down"}]}', 503);
    });
    final kitsu = _kitsu(ItemType.manga);
    final added = await failure(
      () => kitsu.update(Track(mediaId: 4, status: TrackStatus.reading), true),
    );
    expect((added as TrackerHttpException).isRefusal, isTrue);
    expect(
      '${await failure(() => kitsu.search('x', true))}',
      'Kitsu: Down (HTTP 503)',
    );
  });

  test("a list says how far a series is and what is out, and Trakt's leaves "
      'finished ones to theirs', () async {
    Map<String, Object> seen(int season, int count) => {
      'number': season,
      'episodes': [
        for (var i = 1; i <= count; i++) {'number': i},
      ],
    };
    Map<String, Object> show(String title, String status, int aired) => {
      'title': title,
      'status': status,
      'aired_episodes': aired,
      'ids': {'trakt': 1, 'slug': title},
    };
    final asked = <String>[];
    _answer((request) {
      asked.add(request.url.path);
      return switch (request.url.path) {
        '/sync/all-items/anime/watching' => {
          'anime': [
            {
              'last_watched_at': '2026-01-01T00:00:00Z',
              'watched_episodes_count': 3,
              'total_episodes_count': 12,
              'show': {
                'title': 'Over',
                'ids': {'simkl': 1},
              },
            },
            {
              'last_watched_at': '2026-02-01T00:00:00Z',
              'watched_episodes_count': 9,
              'total_episodes_count': 12,
              'not_aired_episodes_count': 1,
              'show': {
                'title': 'Weekly',
                'ids': {'simkl': 2},
              },
            },
          ],
        },
        '/sync/all-items/movies/plantowatch' => http.Response('null', 200),
        '/sync/watched/shows' => [
          {
            'last_watched_at': '2026-01-01T00:00:00Z',
            'show': show('Weekly', 'returning series', 15),
            'seasons': [seen(0, 2), seen(1, 12), seen(2, 1)],
          },
          {
            'last_watched_at': '2026-02-01T00:00:00Z',
            'show': show('Done', 'ended', 6),
            'seasons': [seen(1, 6)],
          },
        ],
        '/sync/watchlist/movies' => [
          {
            'listed_at': '2026-01-01T00:00:00Z',
            'movie': {
              'title': 'Film',
              'ids': {'trakt': 3},
            },
          },
        ],
        final path => http.Response('$path is not asked', 404),
      };
    });

    Future<List<Object?>> list(
      BaseTracker tracker,
      TrackStatus status, {
      bool films = false,
    }) async => [
      for (final entry in await tracker.listed(status, films))
        (entry.title, entry.lastChapterRead, entry.totalChapter, entry.aired),
    ];

    expect(await list(_simkl(), TrackStatus.watching), [
      ('Weekly', 9, 12, 11),
      ('Over', 3, 12, null),
    ]);
    expect(await list(_simkl(), TrackStatus.planToWatch, films: true), isEmpty);
    expect(await list(_trakt(), TrackStatus.watching), [('Weekly', 13, 0, 15)]);
    expect(await list(_trakt(), TrackStatus.completed), [('Done', 6, 6, null)]);
    expect(await list(_trakt(), TrackStatus.planToWatch, films: true), [
      ('Film', 0, 1, null),
    ]);
    asked.clear();
    expect(await list(_trakt(), TrackStatus.dropped), isEmpty);
    expect(asked, isEmpty);
  });

  test("Trakt's lists and history are read to the last page", () async {
    final asked = <Uri>[];
    _answer((request) {
      asked.add(request.url);
      final page = int.parse(request.url.queryParameters['page'] ?? '1');
      final rows = switch (request.url.path) {
        '/sync/history/shows/9' => [
          for (var i = 0; i < 2; i++)
            {
              'type': 'episode',
              'episode': {'season': 1, 'number': page * 2 - i},
            },
        ],
        '/sync/watched/shows' => [
          {
            'show': {
              'title': 'Show $page',
              'ids': {'trakt': page},
            },
            'seasons': const [],
          },
        ],
        '/shows/9' => {'status': 'returning series'},
        final path => http.Response('$path is not asked', 404),
      };
      return rows is http.Response
          ? rows
          : http.Response(
              jsonEncode(rows),
              200,
              headers: {'x-pagination-page-count': '3'},
            );
    });
    final long = await _trakt().findLibItem(
      Track(
        mediaId: 9,
        trackingUrl: 'https://trakt.tv/shows/x',
        status: TrackStatus.watching,
      ),
      false,
    );
    expect(long!.lastChapterRead, 6);
    final shows = await _trakt().listed(TrackStatus.watching, false);
    expect({for (final show in shows) show.mediaId}, {1, 2, 3});
    expect(asked.last.queryParameters['extended'], 'full,progress');
  });

  test('a list of books holds the manga or the novels', () async {
    _answer((request) {
      if (request.url.host.contains('kitsu')) {
        return {
          'data': [
            for (final id in const [1, 2])
              {
                'id': '10$id',
                'attributes': {'status': 'current', 'progress': 4},
                'relationships': {
                  'manga': {
                    'data': {'type': 'manga', 'id': '$id'},
                  },
                },
              },
          ],
          'included': [
            for (final (id, kind) in const [(1, 'manga'), (2, 'novel')])
              {
                'id': '$id',
                'attributes': {'canonicalTitle': 'a $kind', 'subtype': kind},
              },
          ],
        };
      }
      return {
        'data': [
          for (final (id, kind) in const [(1, 'manga'), (2, 'light_novel')])
            {
              'node': {
                'id': id,
                'title': 'a ${kind.split('_').last}',
                'media_type': kind,
              },
              'list_status': {'status': 'reading', 'num_chapters_read': 4},
            },
        ],
      };
    });
    for (final (kind, title) in const [
      (ItemType.manga, 'a manga'),
      (ItemType.novel, 'a novel'),
    ]) {
      for (final tracker in <BaseTracker>[_mal(kind), _kitsu(kind)]) {
        final entries = await tracker.listed(TrackStatus.reading, true);
        expect(
          [for (final entry in entries) (entry.title, entry.lastChapterRead)],
          [(title, 4)],
          reason: '${tracker.runtimeType}',
        );
      }
    }
  });

  test('a list longer than one AniList page is read to its end', () async {
    _answer((request) {
      final page = jsonDecode(request.body)['variables']['page'] as int;
      return {
        'data': {
          'Page': {
            'pageInfo': {'hasNextPage': page < 3},
            'mediaList': [
              {
                'id': page,
                'status': 'PLANNING',
                'media': {
                  'id': page,
                  'title': {'userPreferred': 'T$page'},
                  'coverImage': {'large': ''},
                },
              },
            ],
          },
        },
      };
    });

    final planned = await _anilist(ItemType.manga)
        .listed(TrackStatus.planToRead, true);

    expect([for (final entry in planned) entry.mediaId], [1, 2, 3]);
  });

  test(
    'a rating and a date go along only when they were changed here',
    () async {
      var sent = <String>[];
      _answer((request) {
        if (request.method == 'GET') return [];
        sent.add('${request.url.path} ${request.body}');
        return {
          'data': {
            'id': '9',
            'SaveMediaListEntry': {'id': 9},
          },
          'status': 'reading',
          'num_chapters_read': 3,
          'num_episodes_watched': 3,
          'score': 7,
        };
      });
      Track entry({int read = 2, int score = 7}) => Track(
        mediaId: 4,
        libraryId: 9,
        status: TrackStatus.watching,
        lastChapterRead: read,
        score: score,
        startedReadingDate: 0,
        finishedReadingDate: 0,
        trackingUrl: 'https://trakt.tv/shows/x',
      );
      final fields = RegExp(
        'score|rating|startedAt|start_date',
        caseSensitive: false,
      );

      for (final tracker in <BaseTracker>[
        _mal(ItemType.anime),
        _anilist(ItemType.anime),
        _kitsu(ItemType.anime),
        _simkl(),
        _trakt(),
      ]) {
        sent = [];
        await tracker.update(entry(read: 3), false, before: entry());
        expect(sent, everyElement(isNot(contains(fields))), reason: '$tracker');
        expect(sent, hasLength(1));

        sent = [];
        await tracker.update(
          entry(score: 8),
          false,
          before: entry(),
          rated: true,
        );
        expect(sent.join(), contains(fields), reason: '$tracker');
      }
    },
  );

  test('a movie on Simkl is one part, watched once its list says so', () async {
    var list = 'plantowatch';
    _answer(
      (request) => [
        {'result': true, 'list': list},
      ],
    );
    Track movie() => Track(
      mediaId: 4,
      lastChapterRead: 1,
      status: TrackStatus.watching,
      trackingUrl: 'https://simkl.com/movies/4',
    );
    for (final (said, read) in [('plantowatch', 0), ('completed', 1)]) {
      list = said;
      final found = (await _simkl().findLibItem(movie(), false))!;
      expect((found.totalChapter, found.lastChapterRead), (1, read));
    }
  });

  test('a movie Trakt has watched is not played again', () async {
    final sent = <String>[];
    var plays = <Object>[];
    _answer((request) {
      if (request.method == 'GET') return plays;
      sent.add(request.url.path);
      return {};
    });
    Track movie(int score) => Track(
      mediaId: 4,
      status: TrackStatus.completed,
      score: score,
      trackingUrl: 'https://trakt.tv/movies/x',
    );

    await _trakt().update(movie(0), false);
    plays = [{}];
    await _trakt().update(movie(8), false, before: movie(8), rated: true);
    await _trakt().update(movie(0), false, before: movie(0), rated: true);

    expect(sent, ['/sync/history', '/sync/ratings', '/sync/ratings/remove']);
  });

  test('a MyAnimeList date of only a year is left alone', () async {
    _answer(
      (_) => {
        'num_chapters': 9,
        'my_list_status': {
          'status': 'reading',
          'num_chapters_read': 3,
          'score': 0,
          'start_date': '2015',
        },
      },
    );

    final track = await _mal(ItemType.manga)
        .findLibItem(Track(mediaId: 4, status: TrackStatus.reading), true);

    expect(track!.lastChapterRead, 3);
    expect(track.startedReadingDate, isNull);
  });

  test('an anime being rewatched on MyAnimeList stays completed', () async {
    var form = <String, String>{};
    _answer((request) {
      form = request.bodyFields;
      return {
        'status': 'completed',
        'is_rewatching': true,
        'num_episodes_watched': 2,
        'score': 0,
      };
    });

    await _mal(ItemType.anime).update(
      Track(mediaId: 4, lastChapterRead: 2, status: TrackStatus.reWatching),
      false,
    );

    expect(form['status'], 'completed');
    expect(form['is_rewatching'], 'true');
  });

  test('a manga being re-read on MyAnimeList stays completed', () async {
    var form = <String, String>{};
    _answer((request) {
      form = request.bodyFields;
      return {
        'status': 'completed',
        'is_rereading': true,
        'num_chapters_read': 2,
        'score': 0,
      };
    });

    await _mal(ItemType.manga).update(
      Track(mediaId: 4, lastChapterRead: 2, status: TrackStatus.reReading),
      true,
    );

    expect(form['status'], 'completed');
    expect(form['is_rereading'], 'true');
  });

  test('each tracker is asked its own way to take a title off', () async {
    final sent = <String>[];
    var status = 200;
    var deleted = true;
    _answer((request) {
      final body = request.body.isEmpty
          ? ''
          : ' ${jsonEncode(jsonDecode(request.body))}';
      sent.add('${request.method} ${request.url.path}$body');
      return http.Response(
        '{"data":{"DeleteMediaListEntry":{"deleted":$deleted}}}',
        status,
      );
    });
    Track track() => Track(
      mediaId: 4,
      libraryId: 9,
      trackingUrl: 'https://trakt.tv/shows/x',
      status: TrackStatus.watching,
    );

    await _mal(ItemType.anime).remove(track(), false);
    await _kitsu(ItemType.anime).remove(track(), false);
    await _anilist(ItemType.anime).remove(track(), false);
    await _simkl().remove(track(), false);
    await _trakt().remove(track(), false);

    expect(sent[0], 'DELETE /v2/anime/4/my_list_status');
    expect(sent[1], 'DELETE /api/edge/library-entries/9');
    expect(sent[2], contains('DeleteMediaListEntry'));
    expect(sent[2], contains('"variables":{"id":9}'));
    expect(
      sent[3],
      'POST /sync/history/remove {"shows":[{"ids":{"simkl":4}}]}',
    );
    expect(sent.skip(4), [
      for (final list in ['history', 'watchlist', 'ratings'])
        'POST /sync/$list/remove {"shows":[{"ids":{"trakt":4}}]}',
    ]);

    deleted = false;
    await expectLater(
      _anilist(ItemType.anime).remove(track(), false),
      throwsException,
    );

    status = 404;
    await _mal(ItemType.manga).remove(track(), true);
    await _kitsu(ItemType.manga).remove(track(), true);
    status = 500;
    await expectLater(
      _mal(ItemType.manga).remove(track(), true),
      throwsA(isA<TrackerHttpException>()),
    );
  });

  test(
    'progress set back on the card is taken out on Trakt and Simkl',
    () async {
      final sent = <String, Object?>{};
      _answer((request) {
        if (request.method == 'GET') {
          return [
            for (final (season, number) in [(1, 1), (1, 2), (2, 1), (2, 2)])
              {
                'type': 'episode',
                'episode': {'season': season, 'number': number},
              },
          ];
        }
        sent[request.url.path] = jsonDecode(request.body);
        return {};
      });
      Track show(int read) => Track(
        mediaId: 9,
        libraryId: 1,
        lastChapterRead: read,
        trackingUrl: 'https://trakt.tv/shows/x',
        status: TrackStatus.watching,
      );

      await _trakt().update(show(1), false, before: show(4));

      expect(sent, {
        '/sync/history/remove': {
          'shows': [
            {
              'ids': {'trakt': 9},
              'seasons': [
                {
                  'number': 1,
                  'episodes': [
                    {'number': 2},
                  ],
                },
                {
                  'number': 2,
                  'episodes': [
                    {'number': 1},
                    {'number': 2},
                  ],
                },
              ],
            },
          ],
        },
      });

      sent.clear();
      await _simkl().update(show(1), false, before: show(3));

      expect(sent['/sync/history/remove'], {
        'shows': [
          {
            'ids': {'simkl': 9},
            'episodes': [
              {'number': 2},
              {'number': 3},
            ],
          },
        ],
      });
    },
  );

  test('a season list Trakt does not give sends no episode', () async {
    final sent = <String>[];
    _answer((request) {
      if (request.method != 'GET') sent.add(request.url.path);
      return request.url.path.endsWith('/seasons')
          ? http.Response('{}', 503)
          : [];
    });

    await expectLater(
      _trakt().update(
        Track(
          mediaId: 9,
          lastChapterRead: 14,
          trackingUrl: 'https://trakt.tv/shows/x',
          status: TrackStatus.watching,
        ),
        false,
      ),
      throwsA(isA<TrackerHttpException>()),
    );
    expect(sent, isEmpty);
  });
}
