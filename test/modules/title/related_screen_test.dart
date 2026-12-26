import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/listed_season.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/modules/title/widgets/related_screen.dart';
import 'package:mangayomi/services/discovery/anilist_limit.dart';
import 'package:mangayomi/services/discovery/search_target.dart';
import 'package:mangayomi/services/discovery/service_availability.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/web_answers.dart';

Map<String, Object?> _media(
  int id,
  String title, {
  String type = 'ANIME',
  String format = 'TV',
  int? episodes,
  int year = 2023,
  int month = 9,
}) => {
  'id': id,
  'title': {'romaji': title, 'english': title},
  'type': type,
  'format': format,
  'episodes': episodes,
  'startDate': {'year': year, 'month': month},
};

Map<String, Object?> _edge(String relation, Map<String, Object?> node) => {
  'relationType': relation,
  'node': node,
};

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  late Isar db;

  setUpAll(() async {
    db = await openTestDb();
  });

  tearDownAll(() async {
    clearAnilistLimit();
    ServiceAvailability.forget();
  });

  void title(int id, String name, {ItemType type = ItemType.anime}) {
    db.mangas.putSync(
      Manga(
        id: id,
        source: 's',
        author: '',
        artist: '',
        genre: const [],
        imageUrl: '',
        lang: 'en',
        link: '/$id',
        name: name,
        status: Status.ongoing,
        description: '',
        sourceId: 1,
        favorite: true,
        itemType: type,
      ),
    );
  }

  final season1 = _media(100, 'Frieren', episodes: 28);
  final season2 = _media(101, 'Frieren 2nd Season', episodes: 10, year: 2026);
  final movie = _media(102, 'Frieren Movie', format: 'MOVIE', year: 2027);

  testWidgets('one page shows the order, the other forms and what is alike, '
      'marks what the library holds, and a failed part keeps to itself', (
    tester,
  ) async {
    db.writeTxnSync(() {
      title(1, 'Frieren');
      title(2, '葬送的芙莉莲 第二季');
      title(3, 'Frieren', type: ItemType.manga);
      for (var i = 1; i <= 2; i++) {
        final chapter = Chapter(mangaId: 1, name: 'Episode $i', isRead: true)
          ..manga.value = db.mangas.getSync(1);
        db.chapters.putSync(chapter);
        chapter.manga.saveSync();
      }
      db.tracks.putAllSync([
        Track(
          mangaId: 1,
          syncId: 2,
          mediaId: 100,
          itemType: ItemType.anime,
          status: TrackStatus.watching,
        ),
        Track(
          mangaId: 2,
          syncId: 2,
          mediaId: 101,
          itemType: ItemType.anime,
          status: TrackStatus.planToWatch,
        ),
      ]);
    });

    var recommendationsDown = true;
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map;
      final id = (body['variables'] as Map)['id'];
      if ('${body['query']}'.contains('recommendations(')) {
        if (recommendationsDown) {
          return _json({
            'errors': [
              {'message': 'no list today'},
            ],
          });
        }
        return _json({
          'data': {
            'Media': {
              'recommendations': {
                'nodes': [
                  {'mediaRecommendation': _media(7, 'Mushishi')},
                ],
              },
            },
          },
        });
      }
      final (self, relations) = switch (id) {
        100 => (
          season1,
          [
            _edge('SEQUEL', season2),
            _edge('SIDE_STORY', movie),
            _edge(
              'ADAPTATION',
              _media(5, 'Frieren', type: 'MANGA', format: 'MANGA'),
            ),
          ],
        ),
        _ => (season2, [_edge('PREQUEL', season1)]),
      };
      return _json({
        'data': {
          'Media': {
            ...self,
            'relations': {'edges': relations},
          },
        },
      });
    });

    useScreen(tester, const Size(400, 1600));

    Future<void> settle() => pumpFrames(tester, 20);

    Object? opened;
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const RelatedScreen(mangaId: 1)),
        for (final path in ['/findTitle', '/manga-reader/detail'])
          GoRoute(
            path: path,
            builder: (_, state) {
              opened = state.extra;
              return const Scaffold(body: Text('elsewhere'));
            },
          ),
      ],
    );
    addTearDown(router.dispose);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        testRouterApp(router, theme: testTheme(brightness: Brightness.dark)),
      );
      await settle();

      expect(tester.takeException(), isNull);
      expect(find.text('IN ORDER'), findsOneWidget);
      expect(find.text('28 episodes · 2 watched'), findsOneWidget);
      expect(find.text('You are here'), findsOneWidget);
      expect(find.byIcon(Symbols.add_rounded), findsOneWidget);
      expect(find.text('THE SAME STORY'), findsOneWidget);
      expect(find.text('Manga'), findsWidgets);
      expect(find.text('in your library'), findsOneWidget);
      expect(find.text('IF YOU LIKE THIS'), findsOneWidget);
      expect(find.textContaining('no list today'), findsOneWidget);

      recommendationsDown = false;
      await tester.tap(find.text('Retry'));
      await settle();
      expect(find.text('Mushishi'), findsWidgets);
      expect(find.textContaining('no list today'), findsNothing);

      await tester.tap(find.text('Frieren 2nd Season'));
      await settle();
      expect(opened, 2);
      router.pop();
      await settle();

      await tester.tap(find.text('Frieren Movie'));
      await settle();
      final (target, names) = opened! as (SearchTarget, TitleNames);
      expect(target.query, 'Frieren Movie');
      expect(names.english, 'Frieren Movie');
      router.pop();
      await settle();

      opened = null;
      await tester.tap(find.bySemanticsLabel('Mushishi').first);
      await settle();
      expect(find.text('Search all sources'), findsOneWidget);
      expect(opened, isNull);
      await tester.tap(find.text('Search all sources'));
      await settle();
      expect((opened! as (SearchTarget, TitleNames)).$1.query, 'Mushishi');
    }, () => client);
    await tester.pumpWidget(const SizedBox());
    await settle();
  }, timeout: const Timeout(Duration(minutes: 1)));

  testWidgets('the order shows while the site asked for sequels is still '
      'answering', (tester) async {
    db.writeTxnSync(() {
      db.mangas.clearSync();
      db.chapters.clearSync();
      db.tracks.clearSync();
      title(1, 'Frieren 2nd Season');
      db.trackPreferences.putSync(TrackPreference(syncId: 1, username: 'me'));
      db.tracks.putAllSync([
        for (final (syncId, mediaId) in [(1, 55), (2, 101)])
          Track(
            mangaId: 1,
            syncId: syncId,
            mediaId: mediaId,
            itemType: ItemType.anime,
            status: TrackStatus.watching,
          ),
      ]);
    });
    final site = Completer<http.Response>();
    answerWeb((_) => site.future);
    final client = MockClient((request) async {
      if (request.url.host == 'kitsu.app') return _json({'data': []});
      final body = jsonDecode(request.body) as Map;
      final id = (body['variables'] as Map)['id'];
      final (self, relations) = id == 101
          ? (season2, [_edge('PREQUEL', season1)])
          : (season1, [_edge('SEQUEL', season2)]);
      return _json({
        'data': {
          'Media': {
            ...self,
            'relations': {'edges': relations},
            'recommendations': {'nodes': []},
          },
        },
      });
    });
    Future<void> settle() => pumpFrames(tester, 20);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        testApp(
          const RelatedScreen(mangaId: 1),
          theme: testTheme(brightness: Brightness.dark),
        ),
      );
      await settle();
      expect(find.text('You are here'), findsOneWidget);

      site.complete(
        _json({
          'data': [
            {
              'id': '56',
              'anilist_id': null,
              'image_url': '',
              'episodes': '12',
              'title': 'Frieren 3rd Season',
              'group': '',
              'group_id': '',
              'period': '',
              'score': '8',
              'score_users': '1',
              'type': 'TV',
              'reason': [
                {'id': '55', 'image_url': '', 'title': ''},
              ],
            },
          ],
        }),
      );
      await settle();
      tester.takeException();
      expect(find.text('Frieren 3rd Season'), findsOneWidget);
    }, () => client);
    await tester.pumpWidget(const SizedBox());
    await settle();
  }, timeout: const Timeout(Duration(minutes: 1)));

  testWidgets('a title of several seasons stands at the one being watched, and '
      'each counts its own episodes', (tester) async {
    db.writeTxnSync(() {
      db.mangas.clearSync();
      db.chapters.clearSync();
      db.tracks.clearSync();
      title(1, '葬送的芙莉莲');
      db.mangas.putSync(
        db.mangas.getSync(1)!
          ..seasons = ListedSeason.encode(const [
            ListedSeason(aniListId: 100, name: '', season: 1, begins: 1),
            ListedSeason(aniListId: 101, name: '', season: 2, begins: 29),
          ]),
      );
      for (var i = 1; i <= 38; i++) {
        db.chapters.putSync(
          Chapter(mangaId: 1, name: '第$i集', isRead: i <= 30)
            ..manga.value = db.mangas.getSync(1),
        );
      }
      for (final id in [100, 101]) {
        db.tracks.putSync(
          Track(
            mangaId: 1,
            syncId: 2,
            mediaId: id,
            itemType: ItemType.anime,
            status: TrackStatus.watching,
          ),
        );
      }
    });
    final third = _media(103, 'Frieren 3rd Season', episodes: 10, year: 2028);
    final client = MockClient((request) async {
      final id = ((jsonDecode(request.body) as Map)['variables'] as Map)['id'];
      final (self, relations) = switch (id) {
        100 => (season1, [_edge('SEQUEL', season2)]),
        101 => (season2, [_edge('PREQUEL', season1), _edge('SEQUEL', third)]),
        _ => (third, [_edge('PREQUEL', season2)]),
      };
      return _json({
        'data': {
          'Media': {
            ...self,
            'relations': {'edges': relations},
            'recommendations': {'nodes': []},
          },
        },
      });
    });
    useScreen(tester, const Size(400, 1600));

    await http.runWithClient(() async {
      await tester.pumpWidget(
        testApp(
          const RelatedScreen(mangaId: 1),
          theme: testTheme(brightness: Brightness.dark),
        ),
      );
      await pumpFrames(tester, 20);
      final here = tester.getCenter(find.text('You are here')).dy;
      final row = tester.getRect(
        find.widgetWithText(ShioriListRow, 'Frieren 2nd Season'),
      );
      expect(here, inInclusiveRange(row.top, row.bottom));
      expect(find.text('28 episodes · watched'), findsOneWidget);
      expect(find.text('10 episodes · 2 watched'), findsOneWidget);
      expect(find.byIcon(Symbols.check_rounded), findsOneWidget);
    }, () => client);
    await tester.pumpWidget(const SizedBox());
    await pumpFrames(tester, 20);
  });
}
