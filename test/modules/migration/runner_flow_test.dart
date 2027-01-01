import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/migration/change_source_screen.dart';
import 'package:mangayomi/modules/migration/mass_migration_destination_screen.dart';
import 'package:mangayomi/modules/migration/mass_migration_runner_screen.dart';
import 'package:mangayomi/modules/migration/models/mass_migration_models.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_resolved_item_card.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_summary_phase.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/services/search.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';

void main() {
  testWidgets('sideways its end stays clear of the notch', (tester) async {
    tester.view.padding = tester.view.viewPadding = FakeViewPadding(
      left: 59 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: MassMigrationSummaryPhase(
            moved: 0,
            total: 1,
            to: 'New',
            lost: const [],
            left: const [
              (
                name: 'Left behind',
                why: 'Not found',
                actionLabel: null,
                onAction: null,
                busy: false,
              ),
            ],
            onExit: () {},
          ),
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.byIcon(Symbols.error_outline_rounded)).dx,
      59 + 16,
    );
  });

  late Isar db;

  setUpAll(() async {
    db = await openTestDb();
  });

  Manga title(String name) => Manga(
    source: 'Old',
    author: '',
    artist: '',
    genre: [],
    imageUrl: '',
    lang: 'en',
    link: '/$name',
    name: name,
    status: Status.unknown,
    description: '',
    sourceId: 1,
    favorite: true,
  );

  testPage('two titles are matched at once, the screen stays on, and '
      'leaving goes back where the migration began', (tester) async {
    useScreen(tester, const Size(400, 800));
    tester.view.padding = const FakeViewPadding(bottom: 100);
    final titles = [title('One'), title('Two'), title('Three')];
    db.writeTxnSync(() => db.mangas.putAllSync(titles));
    final held = <bool>[];
    final apply = KeepAwake.apply;
    KeepAwake.apply = (on) async => held.add(on);
    addTearDown(() => KeepAwake.apply = apply);
    final asked = <Completer<MPages?>>[];
    final navigator = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchProvider.overrideWith((ref, args) {
            final answer = Completer<MPages?>();
            asked.add(answer);
            return answer.future;
          }),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          theme: testTheme(brightness: Brightness.dark),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: Text('Where it began')),
        ),
      ),
    );
    for (final page in [
      const Scaffold(body: Text('Pick a source')),
      MassMigrationRunnerScreen(
        groups: [
          MassMigrationSourceGroup(
            sourceName: 'Old',
            itemType: ItemType.manga,
            items: titles,
          ),
        ],
        destinationSource: Source(id: 2, name: 'New', lang: 'en'),
      ),
    ]) {
      unawaited(
        navigator.currentState!.push(
          createRoute(page: page, name: massMigrationRoute),
        ),
      );
    }
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(asked, hasLength(2));
    expect(held, [true]);

    for (var i = 0; i < asked.length; i++) {
      i == 0
          ? asked[i].completeError(Exception('SocketException'))
          : asked[i].complete(null);
      await tester.pump();
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(held.last, isFalse);

    unawaited(navigator.currentState!.maybePop());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SocketException'), findsNothing);
    final before = asked.length;
    await tester.tap(find.text('Retry failed'));
    await tester.pump();
    expect(asked, hasLength(before + 1));
    for (var i = before; i < asked.length; i++) {
      asked[i].complete(null);
      await tester.pump();
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Retry failed'), findsNothing);

    expect(
      tester
          .getBottomLeft(find.widgetWithText(ShioriButton, 'Finish review'))
          .dy,
      lessThanOrEqualTo(700),
      reason: 'the floating tabs cover what is below',
    );
    await tester.tap(find.text('Finish review'));
    await tester.pumpAndSettle();
    unawaited(navigator.currentState!.maybePop());
    await tester.pumpAndSettle();
    expect(find.text('Where it began'), findsOneWidget);
    expect(navigator.currentState!.canPop(), isFalse);
  });

  testPage('what needs help stands first, and a title whose place the new '
      'source lacks is not ticked', (tester) async {
    tester.view.physicalSize =
        const Size(800, 2400) * tester.view.devicePixelRatio;
    addTearDown(tester.view.reset);
    final titles = [title('Moves'), title('Loses'), title('Missing')];
    db.writeTxnSync(() {
      db.mangas.putAllSync(titles);
      for (final t in titles) {
        for (var n = 1; n <= 2; n++) {
          db.chapters.putSync(
            Chapter(mangaId: t.id, name: 'Chapter $n', url: '/$n', isRead: true)
              ..manga.value = t,
          );
        }
      }
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchProvider.overrideWith(
            (ref, args) async => args.query == 'Missing'
                ? null
                : MPages(
                    list: [MManga(name: args.query, link: '/${args.query}')],
                    hasNextPage: false,
                  ),
          ),
          getDetailProvider.overrideWith(
            (ref, args) async => MManga(
              chapters: [
                if (args.url == '/Moves') MChapter(name: 'Chapter 2', url: '2'),
                MChapter(name: 'Chapter 1', url: '1'),
              ],
            ),
          ),
        ],
        child: MaterialApp(
          theme: testTheme(brightness: Brightness.dark),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MassMigrationRunnerScreen(
            groups: [
              MassMigrationSourceGroup(
                sourceName: 'Old',
                itemType: ItemType.manga,
                items: titles,
              ),
            ],
            destinationSource: Source(id: 2, name: 'New', lang: 'en'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widgetList<MassMigrationResolvedItemCard>(
            find.byType(MassMigrationResolvedItemCard),
          )
          .map((card) => (card.item.sourceItem.name, card.item.shouldMigrate)),
      [('Missing', false), ('Loses', false), ('Moves', true)],
    );
    expect(
      find.text('Your progress in 1 chapter not listed there will be lost.'),
      findsOneWidget,
    );
  });

  testPage('a second try that would lose something asks first', (tester) async {
    useTestFolders();
    useScreen(tester, const Size(800, 3000));
    final late = title('Late');
    db.writeTxnSync(() {
      db.mangas.putSync(late);
      for (final (i, name) in ['Chapter 1', 'Chapter 2'].indexed) {
        db.chapters.putSync(
          Chapter(mangaId: late.id, name: name, url: '/$i', isBookmarked: true)
            ..manga.value = late,
        );
      }
    });
    String? source() => db.mangas.getSync(late.id!)!.source;
    var answers = false;

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          searchProvider.overrideWith(
            (ref, args) async => answers
                ? MPages(
                    list: [MManga(name: args.query, link: '/${args.query}')],
                    hasNextPage: false,
                  )
                : throw Exception('no answer'),
          ),
          getDetailProvider.overrideWith(
            (ref, args) async => MManga(
              chapters: [MChapter(name: 'Chapter 1', url: '/new')],
            ),
          ),
        ],
        child: testApp(
          MassMigrationRunnerScreen(
            groups: [
              MassMigrationSourceGroup(
                sourceName: 'Old',
                itemType: ItemType.manga,
                items: [late],
              ),
            ],
            destinationSource: Source(id: 2, name: 'New', lang: 'en'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish review'));
    await tester.pumpAndSettle();

    answers = true;
    final said = find.textContaining('Bookmarks, highlights and notes');
    Future<void> again() async {
      await tester.tap(find.text('Retry'));
      await pumpUntil(tester, () => said.evaluate().isNotEmpty, what: 'said');
      await tester.pumpAndSettle();
    }

    await again();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(source(), 'Old');

    await again();
    await tester.tap(find.text('Change source'));
    await pumpUntil(tester, () => source() == 'New', what: 'the move');
    await handOverQueue(tester);
  });

  testPage('only what stays ticked changes its source, and what fails is '
      'named', (tester) async {
    useTestFolders();
    useScreen(tester, const Size(800, 3000));
    final titles = [title('Goes'), title('Stays'), title('Vanishes')];
    db.writeTxnSync(() {
      db.mangas.putAllSync(titles);
      for (final t in titles) {
        db.chapters.putSync(
          Chapter(mangaId: t.id, name: 'Chapter 1', url: '/old')
            ..manga.value = t,
        );
      }
    });
    Manga stored(int i) => db.mangas.getSync(titles[i].id!)!;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchProvider.overrideWith(
            (ref, args) async => MPages(
              list: [MManga(name: args.query, link: '/${args.query}')],
              hasNextPage: false,
            ),
          ),
          getDetailProvider.overrideWith(
            (ref, args) async => MManga(
              chapters: [MChapter(name: 'Chapter 1', url: '/new')],
            ),
          ),
        ],
        child: testApp(
          MassMigrationRunnerScreen(
            groups: [
              MassMigrationSourceGroup(
                sourceName: 'Old',
                itemType: ItemType.manga,
                items: titles,
              ),
            ],
            destinationSource: Source(id: 2, name: 'New', lang: 'en'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(MassMigrationResolvedItemCard, 'Stays'),
        matching: find.text('Skip'),
      ),
    );
    await tester.pump();
    db.writeTxnSync(() => db.mangas.deleteSync(titles[2].id!));
    await tester.tap(find.text('Change the source of 2 titles'));
    await pumpUntil(
      tester,
      () => find.text('1 of 3 titles moved to New').evaluate().isNotEmpty,
      what: 'the summary',
    );

    expect((stored(0).source, stored(1).source), ('New', 'Old'));
    expect(
      db.chapters
          .filter()
          .mangaIdEqualTo(titles[1].id)
          .findAllSync()
          .single
          .url,
      '/old',
    );
    expect(find.text('Not selected'), findsOneWidget);
    expect(find.text('Vanishes'), findsOneWidget);

    db.writeTxnSync(() => db.mangas.putSync(titles[2]));
    await tester.tap(find.text('Retry'));
    await pumpUntil(
      tester,
      () => find.text('2 of 3 titles moved to New').evaluate().isNotEmpty,
      what: 'the one tried again',
    );
    expect(stored(2).source, 'New');
    expect(find.text('Vanishes'), findsNothing);
    await handOverQueue(tester);
  });

  testPage('of several sources, what is at the new one already stays, and two '
      'that are one title there become one', (tester) async {
    useTestFolders();
    useScreen(tester, const Size(800, 3000));
    final [there, one, same, other] = [
      title('There')..source = 'New',
      title('One'),
      title('Same')..source = 'Older',
      title('Other')..source = 'Older',
    ];
    final titles = [there, one, same, other]
      ..forEach((t) => t.sourceId = t == there ? 2 : null);
    db.writeTxnSync(() {
      db.sources.putSync(
        Source(
          id: 2,
          name: 'New',
          lang: 'en',
          isAdded: true,
          isActive: true,
          itemType: ItemType.manga,
        )..sourceCode = '//',
      );
      db.mangas.putAllSync(titles);
      for (final (t, read) in [(one, 1), (same, 2), (other, 0)]) {
        for (var n = 1; n <= 2; n++) {
          db.chapters.putSync(
            Chapter(
              mangaId: t.id,
              name: 'Chapter $n',
              url: '/$n',
              isRead: n == read,
            )..manga.value = t,
          );
        }
      }
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchProvider.overrideWith(
            (ref, args) async => MPages(
              list: [
                MManga(
                  name: args.query,
                  link: args.query == 'Other' ? '/other' : '/one',
                ),
              ],
              hasNextPage: false,
            ),
          ),
          getDetailProvider.overrideWith(
            (ref, args) async => MManga(
              chapters: [
                for (var n = 2; n > 0; n--)
                  MChapter(name: 'Chapter $n', url: '${args.url}/$n'),
              ],
            ),
          ),
        ],
        child: testApp(
          MassMigrationDestinationScreen(
            groups: buildMassMigrationSourceGroups(
              itemType: ItemType.manga,
              selectedMangas: titles,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of these is there already'), findsOneWidget);
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();

    Iterable<String?> becoming() => tester
        .widgetList<MassMigrationResolvedItemCard>(
          find.byType(MassMigrationResolvedItemCard),
        )
        .map((card) => card.becomesOneWith?.name);
    expect(becoming(), unorderedEquals(['Same', 'One', null]));
    expect(
      find.text(
        'Becomes one title with “One” from Old. What you read in both is kept.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Change the source of 3 titles'));
    await pumpUntil(
      tester,
      () => find.textContaining('moved to New').evaluate().isNotEmpty,
      what: 'the summary',
    );
    final now = db.mangas
        .getAllSync([for (final t in titles) t.id!])
        .nonNulls
        .toList();
    expect(now.map((t) => (t.source, t.link)), [
      ('New', '/There'),
      ('New', '/one'),
      ('New', '/other'),
    ]);
    expect(
      db.chapters
          .filter()
          .mangaIdEqualTo(now[1].id)
          .findAllSync()
          .map((c) => c.isRead),
      [true, true],
    );
    await handOverQueue(tester);
  });

  testPage('a title makes room before another one goes where it stood, and '
      "one is known by its own page's address", (tester) async {
    useTestFolders();
    useScreen(tester, const Size(800, 3000));
    final beta = Source(
      id: 3,
      name: 'Beta',
      lang: 'en',
      isAdded: true,
      isActive: true,
      itemType: ItemType.manga,
    )..sourceCode = '//';
    final here = title('Here')
      ..source = 'New'
      ..sourceId = 2
      ..link = '/dawn-2';
    final [dawn, noon, dusk] = [
      title('Dawn'),
      title('Noon')..source = 'Alpha',
      title('Dusk')
        ..source = 'Beta'
        ..sourceId = 3,
    ];
    final titles = [dawn, noon, dusk];
    db.writeTxnSync(() {
      db.sources.putSync(beta);
      db.mangas.putAllSync([here, ...titles]);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchProvider.overrideWith(
            (ref, args) async => MPages(
              list: [
                MManga(name: args.query, link: '/${args.query.toLowerCase()}'),
              ],
              hasNextPage: false,
            ),
          ),
          getDetailProvider.overrideWith(
            (ref, args) async => MManga(
              link: args.url == '/dawn' ? '/dawn-2' : args.url,
              chapters: [MChapter(name: 'Chapter 1', url: '${args.url}/1')],
            ),
          ),
        ],
        child: testApp(
          MassMigrationRunnerScreen(
            groups: buildMassMigrationSourceGroups(
              itemType: ItemType.manga,
              selectedMangas: titles,
            ),
            destinationSource: Source(id: 2, name: 'New', lang: 'en'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder card(Manga of) => find.byWidgetPredicate(
      (w) => w is MassMigrationResolvedItemCard && w.item.sourceItem == of,
    );
    String? becoming(Manga of) => tester
        .widget<MassMigrationResolvedItemCard>(card(of))
        .becomesOneWith
        ?.name;
    expect(becoming(dawn), 'Here');

    await tester.tap(
      find.descendant(of: card(noon), matching: find.text('Search by hand')),
    );
    await tester.pump(const Duration(seconds: 1));
    final picked = MManga(
      name: 'Dusk',
      link: '/Dusk',
      chapters: [MChapter(name: 'Chapter 1', url: '/Dusk/1')],
    );
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .pop<PickedSource>((source: beta, title: picked, preview: picked));
    await tester.pumpAndSettle();
    expect((becoming(noon), becoming(dusk)), (null, null));

    await tester.tap(find.text('Change the source of 3 titles'));
    await pumpUntil(
      tester,
      () => find.textContaining('moved to').evaluate().isNotEmpty,
      what: 'the summary',
    );
    expect(find.text('Retry'), findsNothing);
    expect(
      {
        for (final t in db.mangas.getAllSync([
          for (final t in [here, ...titles]) t.id!,
        ]).nonNulls)
          (t.id, t.source, t.link),
      },
      {
        (dawn.id, 'New', '/dawn-2'),
        (noon.id, 'Beta', '/Dusk'),
        (dusk.id, 'New', '/dusk'),
      },
    );
    await handOverQueue(tester);
  });
}
