import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/skip_times.dart';
import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/marked_times.dart';

import '../support/test_db.dart';
import '../support/test_paths.dart';
import '../support/titles.dart';

void main() {
  late Isar db;
  late List<Uri> asked;
  late Directory kept;

  setUp(() async {
    db = await openTestDb();
    asked = [];
    kept = testFolder();
  });

  http.Response answer(http.Request request) {
    final Uri(:host, :path) = request.url;
    final said = switch (host) {
      'v3-cinemeta.strem.io' when path.contains('/catalog/movie/') => {
        'metas': [
          for (final (id, year) in [('tt21', 2021), ('tt84', 1984)])
            {'id': id, 'type': 'movie', 'name': 'Dune', 'releaseInfo': '$year'},
        ],
      },
      'v3-cinemeta.strem.io' when path.contains('/meta/movie/') => {
        'meta': {
          'genres': ['Adventure'],
          'runtime': path.contains('tt21') ? '155 min' : '137 min',
        },
      },
      'v3-cinemeta.strem.io' when path.contains('/catalog/') => {
        'metas': [
          {'id': 'tt00', 'type': 'series', 'name': 'Dune'},
        ],
      },
      'v3-cinemeta.strem.io' => {
        'meta': {
          'videos': [
            {'season': 1, 'episode': 1},
          ],
        },
      },
      _ => {
        'intro': [
          {'start_ms': null, 'end_ms': 40000},
        ],
        'credits': [
          {'start_ms': 7920000, 'end_ms': null},
        ],
      },
    };
    if (!host.startsWith('v3')) asked.add(request.url);
    return http.Response(jsonEncode(said), 200);
  }

  Future<(SkipSeries?, List<(int, int)>)> times(
    Chapter episode,
    Duration length, {
    bool offline = false,
    String? down,
    Duration slow = Duration.zero,
  }) async {
    final (film, spans) = await MarkedTimes(
      ServiceNet(
        client: MockClient(
          (request) async => offline || request.url.host == down
              ? throw const SocketException('offline')
              : Future.delayed(slow, () => answer(request)),
        ),
      ),
      keptIn: kept,
    ).of(episode, length);
    return (
      film,
      [for (final s in spans) (s.start.inSeconds, s.end.inSeconds)],
    );
  }

  Chapter film(int id, {String row = 'HD', List<String>? genre}) {
    final title = testManga(
      id: id,
      name: 'Dune',
      itemType: ItemType.anime,
      genre: genre ?? ['Movie'],
    );
    final only = Chapter(id: id, mangaId: id, name: row)..manga.value = title;
    db.writeTxnSync(() {
      db.mangas.putSync(title);
      db.chapters.putSync(only);
    });
    return only;
  }

  test('a film is the one of its name that is as long as the video', () async {
    final row = film(1);
    const length = Duration(minutes: 137, seconds: 20);
    for (final offline in [false, true]) {
      final (found, spans) = await times(row, length, offline: offline);
      expect(found, (imdb: 'tt84', title: 'Dune · 1984', film: true));
      expect(spans, [(0, 40), (7920, 8240)]);
    }
    expect(asked.single.host, 'api.theintrodb.org');
    expect(asked.single.queryParameters, {
      'imdb_id': 'tt84',
      'duration_ms': '8240000',
    });
  });

  test('an only episode as long as a film of its name is that film', () async {
    Future<String?> found(int id, int minutes) async {
      final only = film(id, row: 'Episode 1', genre: const []);
      return (await times(only, Duration(minutes: minutes))).$1?.imdb;
    }

    expect(await found(3, 155), 'tt21');
    expect(await found(4, 45), 'tt00');
  });

  test(
    'what a download guessed without a length is checked once it plays',
    () async {
      final row = film(5);
      expect((await times(row, Duration.zero)).$1?.imdb, 'tt21');
      const length = Duration(minutes: 137);
      expect((await times(row, length, offline: true)).$1?.imdb, 'tt21');
      expect((await times(row, length)).$1?.imdb, 'tt84');
      expect((await times(row, length, offline: true)).$1?.imdb, 'tt84');
    },
  );

  test('half an answer is not kept for good', () async {
    final row = film(6, row: 'Episode 1', genre: const []);
    const length = Duration(minutes: 45);
    await times(row, length, down: 'api.introdb.app');
    asked.clear();
    await times(row, length);
    expect(asked, hasLength(2));
    asked.clear();
    await times(row, length);
    expect(asked, isEmpty);
  });

  test(
    'an episode the site does not know hides nothing of the others',
    () async {
      Chapter episode(int id, int number) {
        final title = testManga(id: id, name: 'Dune', itemType: ItemType.anime);
        final row = Chapter(
          id: id * 10 + number,
          mangaId: id,
          name: 'Episode $number',
        )..manga.value = title;
        db.writeTxnSync(() {
          db.mangas.putSync(title);
          db.chapters.putSync(row);
        });
        return row;
      }

      const length = Duration(minutes: 45);
      expect((await times(episode(7, 2), length)).$1, isNull);
      expect((await times(episode(7, 1), length)).$1?.imdb, 'tt00');

      final atOnce = await Future.wait([
        times(episode(8, 2), length, slow: const Duration(milliseconds: 100)),
        times(episode(8, 1), length),
      ]);
      expect([for (final (found, _) in atOnce) found?.imdb], [null, 'tt00']);
    },
  );

  test('a longer cut of a film is found, and ends later', () async {
    final (found, spans) = await times(film(2), const Duration(minutes: 184));
    expect(found?.imdb, 'tt21');
    expect(spans, [(0, 40), (9660, 11040)]);
  });
}
