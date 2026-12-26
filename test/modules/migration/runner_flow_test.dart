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
import 'package:mangayomi/modules/migration/mass_migration_runner_screen.dart';
import 'package:mangayomi/modules/migration/models/mass_migration_models.dart';
import 'package:mangayomi/modules/migration/widgets/mass_migration_resolved_item_card.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/services/search.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';

void main() {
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

  testWidgets('two titles are matched at once, the screen stays on, and '
      'leaving goes back where the migration began', (tester) async {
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
        sourceGroup: MassMigrationSourceGroup(
          sourceName: 'Old',
          itemType: ItemType.manga,
          items: titles,
        ),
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

    await tester.tap(find.text('Finish review'));
    await tester.pumpAndSettle();
    unawaited(navigator.currentState!.maybePop());
    await tester.pumpAndSettle();
    expect(find.text('Where it began'), findsOneWidget);
    expect(navigator.currentState!.canPop(), isFalse);
  });

  testWidgets('what needs help stands first, and a title whose place the new '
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
            sourceGroup: MassMigrationSourceGroup(
              sourceName: 'Old',
              itemType: ItemType.manga,
              items: titles,
            ),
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

  testWidgets('only what stays ticked changes its source, and what fails is '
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
            sourceGroup: MassMigrationSourceGroup(
              sourceName: 'Old',
              itemType: ItemType.manga,
              items: titles,
            ),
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
      () => find.text('Sources changed').evaluate().isNotEmpty,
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
    expect(find.text('Failed titles'), findsOneWidget);
    expect(find.text('Vanishes'), findsOneWidget);
    await handOverQueue(tester);
  });
}
