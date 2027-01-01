import 'dart:async';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/interface.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/eval/model/filter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/modules/browse/global_search/global_search_screen.dart';
import 'package:mangayomi/modules/browse/global_search/no_sources_reason.dart';
import 'package:mangayomi/modules/source/manga_home_screen.dart';
import 'package:mangayomi/modules/source/widget/source_titles.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/tracker_links.dart';
import 'package:mangayomi/services/get_latest_updates.dart';
import 'package:mangayomi/services/get_popular.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/search.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/supports_latest.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/platform.dart';
import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';
import '../../support/web_answers.dart';

class _Service implements ExtensionService {
  static var textFilters = <String>[];

  @override
  FilterList getFilterList() => FilterList([
    for (final name in textFilters) TextFilter('TextFilter', name, null),
  ]);

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Links implements TrackerLinks {
  final entries = <TrackSearch>[];

  @override
  void found(int mangaId, TrackSearch entry) => entries.add(entry);

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  late Isar db;
  final source = Source(
    id: 1,
    name: 'Demo',
    lang: 'en',
    isAdded: true,
    itemType: ItemType.manga,
  );

  setUpAll(() async {
    createExtensionService = (_, _) => _Service();

    db = await openTestDb();
    await db.writeTxn(() => db.sources.put(source));
  });

  tearDownAll(() async {
    createExtensionService = getExtensionService;
  });

  Future<void> settle(WidgetTester tester) => pumpFrames(tester, 6);

  MPages page(List<String> names, {bool more = false}) => MPages(
    list: [for (final name in names) MManga(name: name, link: '/$name')],
    hasNextPage: more,
  );

  final asked = <String>[];

  var letIn = false;

  Future<void> show(
    WidgetTester tester,
    Widget? screen, {
    GoRouter? router,
    bool latest = true,
    Map<int, MPages Function()> popular = const {},
    Map<String, Future<MPages?>> held = const {},
    TrackerLinks? links,
  }) async {
    asked.clear();
    final theme = testTheme(brightness: Brightness.dark);
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          if (links != null) trackerLinksProvider.overrideWithValue(links),
          headersProvider.overrideWith((ref, _) => const {}),
          supportsLatestProvider.overrideWith((ref, _) => latest),
          getPopularProvider.overrideWith((ref, args) async {
            if (held[args.source.name] case final answer?) return answer;
            asked.add('popular ${args.page}');
            return popular[args.page]?.call() ?? page(['Popular title']);
          }),
          getLatestUpdatesProvider.overrideWith((ref, args) async {
            asked.add('latest ${args.page}');
            return page(['Latest title']);
          }),
          searchProvider.overrideWith((ref, args) async {
            asked.add(
              [
                'search ${args.query}',
                for (final filter in args.filterList.whereType<TextFilter>())
                  if (filter.state.isNotEmpty) '${filter.name}=${filter.state}',
              ].join(' '),
            );
            if (args.query == 'down') throw Exception('HTTP 503');
            if (args.query == 'nothing') return page([]);
            if (args.query == 'checked' && !letIn) {
              throw SourceFailure(
                'HTTP 403',
                SourceProblem.browserCheck,
                check: 'https://demo.test/search',
              );
            }
            if (args.query == 'once' &&
                asked.where((a) => a == 'search once').length == 1) {
              throw Exception('HTTP 503');
            }
            return page(['Found ${args.query}']);
          }),
        ],
        child: router == null
            ? MaterialApp(
                theme: theme,
                builder: MessageHost.over,
                navigatorObservers: [BotToastNavigatorObserver()],
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: screen,
              )
            : MaterialApp.router(
                theme: theme,
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                routerConfig: router,
              ),
      ),
    );
    await settle(tester);
  }

  /// Close the page first or it rereads the sources and holds up the db
  Future<void> closeThen(WidgetTester tester, void Function() change) async {
    await tester.pumpWidget(const SizedBox());
    await handOverQueue(tester);
    db.writeTxnSync(change);
  }

  Future<void> submit(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
  }

  testPage('filters learned late leave a search for words as it is', (
    tester,
  ) async {
    answerWeb(
      (_) async =>
          http.Response('[{"name":"Sort","values":["New"],"state":0}]', 200),
    );
    final mihon = Source(
      id: 1,
      name: 'Demo',
      lang: 'en',
      itemType: ItemType.manga,
    )..sourceCodeLanguage = SourceCodeLanguage.mihon;

    await show(tester, MangaHomeScreen(source: mihon, genre: 'Unknown'));
    expect(mihon.filterList, isNotNull);
    expect(asked, ['search Unknown']);
    await closeThen(tester, () => db.sources.putSync(source));
  });

  testPage('Popular forgets the filters, and a tap on it goes to the top', (
    tester,
  ) async {
    _Service.textFilters = ['Author'];
    addTearDown(() => _Service.textFilters = []);
    await show(
      tester,
      MangaHomeScreen(source: source, creator: (name: 'Kojima', artist: false)),
      popular: {
        1: () => page([for (var i = 0; i < 60; i++) 'Title $i']),
      },
    );
    expect(asked, ['search  Author=Kojima']);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MangaHomeScreen)),
    )!;
    await tester.tap(find.text(l10n.popular));
    await settle(tester);
    final list = find.byType(SourceTitles);
    await tester.drag(list, const Offset(0, -900));
    await settle(tester);
    expect(find.text('Title 0'), findsNothing);
    await tester.tap(find.text(l10n.popular));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Title 0'), findsOneWidget);

    final material = MaterialLocalizations.of(tester.element(list));
    await tester.tap(find.byTooltip(material.searchFieldLabel));
    await settle(tester);
    await submit(tester, 'slime');
    expect(asked, ['search  Author=Kojima', 'popular 1', 'search slime']);
  });

  testPage('a list pulled down is asked for again, old titles stay meanwhile', (
    tester,
  ) async {
    var tries = 0;
    await show(
      tester,
      MangaHomeScreen(source: source),
      popular: {
        1: () => switch (++tries) {
          1 => page(['Old title']),
          2 => throw Exception('HTTP 503'),
          _ => page(['New title']),
        },
      },
    );
    Future<void> pull() async {
      await tester.fling(find.byType(SourceTitles), const Offset(0, 400), 1000);
      await tester.pump();
      expect(find.text('Old title'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
    }

    await pull();
    expect(find.text('Old title'), findsOneWidget);
    expect(find.textContaining('HTTP 503'), findsOneWidget);
    await pull();
    expect(find.text('Old title'), findsNothing);
    expect(find.text('New title'), findsOneWidget);
    BotToast.cleanAll();
    await settle(tester);
  });

  testPage('a source without a Latest list opens on Popular', (tester) async {
    await show(
      tester,
      MangaHomeScreen(source: source, isLatest: true),
      latest: false,
    );
    expect(find.text('Popular title'), findsOneWidget);
    expect(asked, ['popular 1']);
  });

  testPage('a search opened and closed unused leaves the list alone', (
    tester,
  ) async {
    await show(tester, MangaHomeScreen(source: source, isLatest: true));
    final material = MaterialLocalizations.of(
      tester.element(find.byType(MangaHomeScreen)),
    );
    await tester.tap(find.byTooltip(material.searchFieldLabel));
    await settle(tester);
    expect(find.text('Latest title'), findsOneWidget);
    await submit(tester, '  ');
    await tester.tap(find.byTooltip(material.backButtonTooltip));
    await settle(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Latest title'), findsOneWidget);
    expect(asked, ['latest 1']);

    await tester.tap(find.byTooltip(material.searchFieldLabel));
    await settle(tester);
    await submit(tester, ' slime ');
    expect(find.text('Found slime'), findsOneWidget);
    await tester.tap(find.byTooltip(material.backButtonTooltip));
    await settle(tester);
    expect(find.text('Popular title'), findsOneWidget);
  });

  testPage('words that find nothing here can be tried everywhere', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => MangaHomeScreen(source: source),
        ),
        GoRoute(
          path: '/globalSearch',
          builder: (_, state) {
            final (words, type) = state.extra! as (String?, ItemType);
            return Scaffold(body: Text('everywhere $words ${type.name}'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await show(tester, null, router: router, popular: {1: () => page([])});
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MangaHomeScreen)),
    )!;
    final material = MaterialLocalizations.of(
      tester.element(find.byType(MangaHomeScreen)),
    );
    expect(find.text(l10n.no_result), findsOneWidget);
    expect(find.text(l10n.creator_search_all), findsNothing);

    await tester.tap(find.byTooltip(material.searchFieldLabel));
    await settle(tester);
    await submit(tester, 'nothing');
    await tester.tap(find.text(l10n.creator_search_all));
    await settle(tester);
    expect(find.text('everywhere nothing manga'), findsOneWidget);
  });

  testPage('a page that repeats the last one adds only what is new', (
    tester,
  ) async {
    await show(
      tester,
      MangaHomeScreen(source: source),
      popular: {
        1: () => page(['A', 'B'], more: true),
        2: () => page(['B', 'C'], more: true),
        3: () => page(['C'], more: true),
      },
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MangaHomeScreen)),
    )!;
    for (final (shown, more) in [
      (['A', 'B', 'C'], true),
      (['A', 'B', 'C'], false),
    ]) {
      await tester.ensureVisible(find.text(l10n.load_more));
      await tester.tap(find.text(l10n.load_more));
      await settle(tester);
      for (final name in shown) {
        expect(find.text(name, skipOffstage: false), findsOneWidget);
      }
      expect(
        find.text(l10n.load_more, skipOffstage: false),
        more ? findsOneWidget : findsNothing,
      );
    }
    expect(asked, ['popular 1', 'popular 2', 'popular 3']);
  });

  testPage("leaving the source's settings asks for its list again", (
    tester,
  ) async {
    var domain = 'Old';
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => MangaHomeScreen(source: source),
        ),
        GoRoute(path: '/extension_detail', builder: (_, _) => const Scaffold()),
      ],
    );
    addTearDown(router.dispose);
    await show(
      tester,
      null,
      router: router,
      popular: {
        1: () => page(['$domain title']),
      },
    );
    expect(find.text('Old title'), findsOneWidget);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MangaHomeScreen)),
    )!;
    final material = MaterialLocalizations.of(
      tester.element(find.byType(MangaHomeScreen)),
    );
    await tester.tap(find.byTooltip(material.moreButtonTooltip));
    await settle(tester);
    await tester.tap(find.text(l10n.settings));
    await settle(tester);

    domain = 'New';
    router.pop();
    await settle(tester);
    expect(find.text('New title'), findsOneWidget);
    expect(find.text('Old title'), findsNothing);
  });

  testPage('a source uninstalled in its settings closes its page too', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Browse')),
        ),
        GoRoute(
          path: '/source',
          builder: (_, _) => MangaHomeScreen(source: source),
        ),
        GoRoute(path: '/extension_detail', builder: (_, _) => const Scaffold()),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(
      () => db.writeTxnSync(() => db.sources.putSync(source..isAdded = true)),
    );
    await show(tester, null, router: router);
    unawaited(router.push('/source'));
    await settle(tester);
    final context = tester.element(find.byType(MangaHomeScreen));
    await tester.tap(
      find.byTooltip(MaterialLocalizations.of(context).moreButtonTooltip),
    );
    await settle(tester);
    await tester.tap(find.text(AppLocalizations.of(context)!.settings));
    await settle(tester);

    db.writeTxnSync(
      () => db.sources.putSync(db.sources.getSync(1)!..isAdded = false),
    );
    router.pop();
    await settle(tester);
    expect(find.byType(MangaHomeScreen), findsNothing);
    expect(find.text('Browse'), findsOneWidget);
  });

  testPage("a creator's works come from the source's filter for them, else "
      'from a search by name, and can be looked for everywhere', (
    tester,
  ) async {
    addTearDown(() => _Service.textFilters = []);
    _Service.textFilters = ['Title', 'Author'];
    await show(
      tester,
      MangaHomeScreen(source: source, creator: (name: 'Oda', artist: false)),
    );
    expect(asked, ['search  Author=Oda']);

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => MangaHomeScreen(
            key: const ValueKey('artist'),
            source: source,
            creator: (name: 'Murata', artist: true),
          ),
        ),
        GoRoute(
          path: '/globalSearch',
          builder: (_, state) => Scaffold(
            body: Text('everywhere ${(state.extra as (String?, ItemType)).$1}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await show(tester, null, router: router);
    expect(asked, ['search Murata']);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MangaHomeScreen)),
    )!;
    await tester.tap(find.text(l10n.creator_search_all));
    await settle(tester);
    expect(find.text('everywhere Murata'), findsOneWidget);
  });

  testPage('a list that fails says what to do, on any of its pages', (
    tester,
  ) async {
    await show(
      tester,
      MangaHomeScreen(source: source),
      popular: {1: () => throw Exception('HTTP 429')},
    );
    var l10n = AppLocalizations.of(
      tester.element(find.byType(MangaHomeScreen)),
    )!;
    expect(find.text(l10n.source_problem_busy), findsOneWidget);
    expect(find.text(l10n.source_advice_busy), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await show(
      tester,
      MangaHomeScreen(source: source),
      popular: {
        1: () => page(['A'], more: true),
        2: () => throw Exception('failed host lookup: site.test'),
      },
    );
    l10n = AppLocalizations.of(tester.element(find.byType(MangaHomeScreen)))!;
    await tester.ensureVisible(find.text(l10n.load_more));
    await tester.tap(find.text(l10n.load_more));
    await settle(tester);
    expect(find.text(l10n.source_advice_site_not_found), findsOneWidget);
  });

  testPage("what is added from a source's own page of a tracker's search "
      'is linked to the entry', (tester) async {
    final links = _Links();
    await show(
      tester,
      GlobalSearchScreen(
        itemType: ItemType.manga,
        search: 'slime',
        found: TrackSearch(syncId: 2, title: 'slime'),
      ),
      links: links,
    );
    await tester.tap(find.textContaining('Demo ·'));
    await settle(tester);
    await tester.longPress(find.text('Found slime'));
    await pumpUntil(tester, () => links.entries.isNotEmpty, what: 'the link');
    expect(links.entries.single.title, 'slime');
    await handOverQueue(tester);
  });

  testPage('so is what is added from the page of a source that answered '
      'the search with nothing', (tester) async {
    final links = _Links();
    await show(
      tester,
      GlobalSearchScreen(
        itemType: ItemType.manga,
        search: 'once',
        found: TrackSearch(syncId: 2, title: 'once'),
      ),
      links: links,
    );
    final l10n = AppLocalizations.of(
      tester.element(find.byType(GlobalSearchScreen)),
    )!;
    await tester.tap(find.text(l10n.sources_with_no_results(1)));
    await settle(tester);
    await tester.tap(find.text('Demo'));
    await settle(tester);
    await tester.longPress(find.text('Found once'));
    await pumpUntil(tester, () => links.entries.isNotEmpty, what: 'the link');
    expect(links.entries.single.title, 'once');
    await handOverQueue(tester);
  });

  testPage('a global search notices the pinned switch and new sources', (
    tester,
  ) async {
    db.writeTxnSync(
      () => db.settings.putSync(Settings()..onlyIncludePinnedSources = true),
    );
    await show(
      tester,
      const GlobalSearchScreen(itemType: ItemType.manga, search: 'slime'),
    );
    expect(find.byType(NoSourcesState), findsOneWidget);
    ProviderScope.containerOf(tester.element(find.byType(GlobalSearchScreen)))
        .read(onlyIncludePinnedSourceStateProvider.notifier)
        .set(false);
    await pumpUntil(
      tester,
      () => find.text('Found slime').evaluate().length == 1,
      what: 'the source to be asked',
    );

    db.writeTxnSync(
      () => db.sources.putSync(
        Source(id: 2, name: 'Extra', lang: 'en', isAdded: true),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text('Found slime').evaluate().length == 2,
      what: 'the new source to be asked',
    );
    db.writeTxnSync(() => db.sources.deleteSync(2));
    await pumpUntil(
      tester,
      () => find.text('Found slime').evaluate().length == 1,
      what: 'the source that left',
    );
    await closeThen(tester, () => db.settings.putSync(Settings()));
  });

  testPage('a global search asks again for the same words', (tester) async {
    await show(tester, const GlobalSearchScreen(itemType: ItemType.manga));
    expect(asked, ['popular 1']);
    await submit(tester, ' down ');
    await submit(tester, 'down');
    expect(asked, ['popular 1', 'search down', 'search down']);
    await submit(tester, 'slime');
    expect(find.text('Found slime'), findsOneWidget);
    await submit(tester, 'slime');
    expect(asked.where((a) => a == 'search slime'), hasLength(2));
  });

  testPage('a source whose site checks for a person is asked again once '
      'it lets one in', (tester) async {
    addTearDown(siteChecks.forget);
    await show(tester, const GlobalSearchScreen(itemType: ItemType.manga));
    await submit(tester, 'checked');
    expect(find.textContaining('Demo ·'), findsNothing);
    expect(find.text('1 source with no results'), findsOneWidget);
    letIn = true;
    siteChecks.pass('https://demo.test/search');
    await settle(tester);
    expect(find.text('Found checked'), findsOneWidget);
    expect(find.textContaining('with no results'), findsNothing);
  }, variant: onIPhone);

  testPage('one tap asks the sources that failed again, and only those', (
    tester,
  ) async {
    final others = [
      for (final (id, name) in [(2, 'Empty'), (3, 'Broken')])
        Source(
          id: id,
          name: name,
          lang: 'en',
          isAdded: true,
          itemType: ItemType.manga,
        ),
    ];
    db.writeTxnSync(() => db.sources.putAllSync(others));
    final empty = Future<MPages?>.value(page([]));
    final held = <String, Future<MPages?>>{
      'Empty': empty,
      'Broken': Future<MPages?>.error(Exception('HTTP 503'))..ignore(),
    };
    await show(
      tester,
      const GlobalSearchScreen(itemType: ItemType.manga),
      held: held,
    );
    expect(find.text("2 sources didn't load"), findsOneWidget);
    expect(asked, ['popular 1']);

    held['Empty'] = Future.value(page(['Late']));
    held['Broken'] = Future.value(page(['Back']));
    await tester.tap(find.text('Retry 1 failed source'));
    await settle(tester);
    expect(find.text('Back'), findsOneWidget);
    expect(find.text('Late'), findsNothing);
    expect(asked, ['popular 1']);
    expect(find.text("1 source didn't load"), findsOneWidget);
    expect(find.textContaining('Retry'), findsNothing);
    await closeThen(tester, () => db.sources.deleteAllSync([2, 3]));
  });

  testPage('a search asks only for the covers near sight', (tester) async {
    useTestFolders();
    final asksCovers = <String>{};
    answerWeb((request) async {
      asksCovers.add(request.url.path);
      return http.Response('', 404);
    });
    await show(
      tester,
      const GlobalSearchScreen(itemType: ItemType.manga),
      popular: {
        1: () => MPages(
          list: [
            for (var i = 0; i < 40; i++)
              MManga(
                name: 'Title $i',
                link: '/$i',
                imageUrl: 'https://covers.test/$i.jpg',
              ),
          ],
          hasNextPage: false,
        ),
      },
    );
    await settle(tester);
    expect(find.text('Title 0'), findsOneWidget);
    expect(asksCovers, contains('/0.jpg'));
    expect(asksCovers.length, lessThan(14));
  });

  testPage('a source that answers late does not push the results down', (
    tester,
  ) async {
    final other = Source(
      id: 2,
      name: 'Quick',
      lang: 'en',
      isAdded: true,
      itemType: ItemType.manga,
    );
    db.writeTxnSync(() => db.sources.putSync(other));
    final slow = Completer<MPages?>();
    await show(
      tester,
      const GlobalSearchScreen(itemType: ItemType.manga),
      held: {'Demo': slow.future},
    );
    final quick = tester.getTopLeft(find.textContaining('Quick ·')).dy;
    slow.complete(page(['Late title']));
    await settle(tester);
    expect(tester.getTopLeft(find.textContaining('Quick ·')).dy, quick);
    expect(
      tester.getTopLeft(find.textContaining('Demo ·')).dy,
      greaterThan(quick),
    );
    await closeThen(tester, () => db.sources.deleteSync(2));
  });

  testPage('a global search keeps what has answered above what has not', (
    tester,
  ) async {
    final others = [
      for (final (id, name) in [(2, 'Empty'), (3, 'Slow')])
        Source(
          id: id,
          name: name,
          lang: 'en',
          isAdded: true,
          itemType: ItemType.manga,
        ),
    ];
    db.writeTxnSync(() => db.sources.putAllSync(others));
    final slow = Completer<MPages?>();
    await show(
      tester,
      const GlobalSearchScreen(itemType: ItemType.manga),
      held: {'Empty': Future.value(page([])), 'Slow': slow.future},
    );
    double top(String name) =>
        tester.getTopLeft(find.textContaining('$name ·')).dy;
    expect(top('Demo'), lessThan(top('Slow')));
    expect(
      tester.getSize(find.byType(ShioriSkeleton).first),
      const Size(104, 156),
    );
    final demo = top('Demo');
    slow.complete(page([]));
    await settle(tester);
    expect(top('Demo'), demo);
    expect(find.textContaining('Slow ·'), findsNothing);
    await closeThen(tester, () => db.sources.deleteAllSync([2, 3]));
  });
}
