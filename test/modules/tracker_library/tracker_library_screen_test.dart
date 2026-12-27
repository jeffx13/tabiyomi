import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/tracker_library/shelf_cover.dart';
import 'package:mangayomi/modules/tracker_library/tracker_library_screen.dart';
import 'package:mangayomi/repositories/tracker_library_cache_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';
import '../../support/trackers.dart';
import '../../support/web_answers.dart';

void main() {
  late Isar db;
  late ProviderContainer container;

  setUp(() async {
    db = await openTestDb();
  });

  Future<void> answers(WidgetTester tester) => pumpFrames(tester, 40);

  Future<AppLocalizations> open(WidgetTester tester) async {
    useScreen(tester, const Size(400, 1300));
    container = ProviderContainer();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const TrackerLibraryScreen()),
        for (final path in ['/track', '/manga-reader/detail'])
          GoRoute(
            path: path,
            builder: (_, state) => Scaffold(body: Text('$path ${state.extra}')),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: testRouterApp(router, theme: testTheme()),
      ),
    );
    await answers(tester);
    return AppLocalizations.of(
      tester.element(find.byType(TrackerLibraryScreen)),
    )!;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await answers(tester);
    container.dispose();
  }

  Map<String, Object> entry(
    int id,
    String title, {
    int read = 0,
    int all = 0,
    String status = 'currently_airing',
  }) => {
    'node': {
      'id': id,
      'title': title,
      'status': status,
      'num_episodes': all,
      'num_chapters': all,
      'mean': 8.4,
    },
    'list_status': {
      'status': 'watching',
      'num_episodes_watched': read,
      'num_chapters_read': read,
    },
  };

  Object malAnswer(
    http.Request request, {
    Map<String, List<Object>> own = const {},
    List<Object> public = const [],
  }) => {
    'data': request.url.path.contains('@me')
        ? own[request.url.queryParameters['status']] ?? const []
        : public,
  };

  testWidgets('signed out, tracking says so and leads to the sign-in', (
    tester,
  ) async {
    final l10n = await open(tester);
    expect(find.text(l10n.no_tracker_connected), findsOneWidget);
    await tester.tap(find.widgetWithText(ShioriButton, l10n.login));
    await tester.pumpAndSettle();
    expect(find.text('/track null'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a cover says how far one is and what is new; a title of the '
      'library opens at once', (tester) async {
    answerWeb(
      (request) async => http.Response(
        jsonEncode(
          malAnswer(
            request,
            own: {
              'watching': [
                entry(1, 'Orbit Nine', read: 9, all: 12),
                entry(2, 'Elsewhere', read: 4),
                entry(3, 'Over', read: 9, all: 12, status: 'finished_airing'),
              ],
              'plan_to_watch': [entry(4, 'Kite Season', all: 12)],
            },
            public: [entry(5, 'Star Gatherer')],
          ),
        ),
        200,
      ),
    );
    db.writeTxnSync(() {
      signIn(db, 1, username: 'me');
      for (final (id, media) in const [(11, 1), (13, 3)]) {
        final title = testManga(id: id, itemType: ItemType.anime);
        db.mangas.putSync(title);
        for (var n = 1; n <= 11; n++) {
          final episode = Chapter(
            mangaId: id,
            name: 'Episode $n',
            isRead: n <= 9,
          )..manga.value = title;
          db.chapters.putSync(episode);
          episode.manga.saveSync();
        }
        db.tracks.putSync(
          Track(
            syncId: 1,
            mediaId: media,
            mangaId: id,
            status: TrackStatus.watching,
            itemType: ItemType.anime,
            lastChapterRead: 9,
          ),
        );
      }
    });
    final l10n = await open(tester);
    container.read(currentKindProvider.notifier).set(ItemType.anime);
    await answers(tester);

    Finder on(String title, String words) => find.descendant(
      of: find.widgetWithText(ShelfCover, title),
      matching: find.text(words),
    );
    expect(on('Orbit Nine', l10n.done_of_total('9', '12')), findsOneWidget);
    expect(on('Orbit Nine', l10n.n_new(2)), findsOneWidget);
    expect(on('Elsewhere', l10n.watch_order_episode(4)), findsOneWidget);
    expect(on('Over', l10n.n_new(2)), findsNothing);
    expect(on('Kite Season', l10n.n_episodes(12)), findsOneWidget);
    expect(on('Star Gatherer', '★ 8.4'), findsNWidgets(3));

    await tester.tap(find.text('Orbit Nine'));
    await tester.pumpAndSettle();
    expect(find.text('/manga-reader/detail 11'), findsOneWidget);
    await close(tester);
  });

  testWidgets("a person's list asked long ago is asked again, and stays while "
      'the site is down', (tester) async {
    var down = false;
    answerWeb((request) async {
      if (down) throw http.ClientException('offline');
      return http.Response(
        jsonEncode(
          malAnswer(
            request,
            own: {
              'reading': [entry(1, 'Read elsewhere')],
            },
          ),
        ),
        200,
      );
    });
    db.writeTxnSync(() => signIn(db, 1, username: 'me'));
    final key = '${ownListsOf(1)}manga-reading';
    await tester.runAsync(() async {
      await trackerLibraryCacheRepository.put(key, [
        TrackSearch(title: 'Kept', coverUrl: ''),
      ]);
      await trackerLibraryCacheRepository.expireOwnLists(1);
    });
    await open(tester);
    expect(find.text('Read elsewhere'), findsOneWidget);
    expect(find.text('Kept'), findsNothing);

    down = true;
    await tester.fling(find.byType(ListView).first, const Offset(0, 400), 900);
    await answers(tester);
    expect(find.text('Read elsewhere'), findsOneWidget);
    await close(tester);
  });

  testWidgets('each kind has the trackers that know it, and a search goes to '
      'the one shown', (tester) async {
    final searched = <String>[];
    answerWeb((request) async {
      final path = request.url.path;
      if (request.url.queryParameters['q'] case final words?) {
        searched.add('$path $words');
        return http.Response(
          jsonEncode({
            'data': [entry(8, 'Found it')],
          }),
          200,
        );
      }
      return http.Response(
        request.url.host.contains('simkl') ? '{}' : '{"data": []}',
        200,
      );
    });
    db.writeTxnSync(() {
      signIn(db, 1, username: 'me');
      signIn(db, 4, username: 'me');
    });
    final l10n = await open(tester);
    expect(container.read(currentKindProvider), ItemType.manga);
    expect(find.text('MyAnimeList'), findsOneWidget);
    expect(find.text('Simkl'), findsNothing);

    await tester.tap(find.text(l10n.anime));
    await answers(tester);
    expect(find.text('Simkl'), findsOneWidget);

    await tester.tap(find.byIcon(Symbols.search_rounded));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'orbit ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await answers(tester);
    expect(searched, ['/v2/anime orbit']);
    expect(find.text(l10n.shelf_search_results), findsOneWidget);
    expect(find.text('Found it'), findsOneWidget);

    await tester.tap(find.text(l10n.shelf_search_results));
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsOneWidget);
    expect(searched, hasLength(1));
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byType(BackButtonIcon));
    await answers(tester);
    expect(find.text('Found it'), findsNothing);
    await close(tester);
  });
}
