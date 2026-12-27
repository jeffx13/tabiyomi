import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup.dart';
import 'package:mangayomi/modules/onboarding/onboarding_screen.dart';
import 'package:mangayomi/modules/onboarding/providers/onboarding_state_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/services/local_books/file_scanner.dart';
import 'package:mangayomi/services/local_books/local_folder_providers.dart';
import 'package:mangayomi/services/local_books/scan_report.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/picked_files.dart';
import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';
import '../../support/titles.dart';

void main() {
  late Completer<RepoInfo?> repository;

  setUp(openTestDb);

  Future<void> open(
    WidgetTester tester, [
    List<Manga> titles = const [],
  ]) async {
    useScreen(tester, const Size(400, 2400));
    repository = Completer();
    isar.writeTxnSync(() {
      isar.settings.putSync(Settings()..onboardingCompleted = false);
      isar.mangas.putAllSync(titles);
    });
    final router = GoRouter(
      initialLocation: '/MangaLibrary',
      routes: [
        for (final path in [
          '/MangaLibrary',
          '/AnimeLibrary',
          '/NovelLibrary',
          '/browse',
        ])
          GoRoute(path: path, builder: (_, _) => Text(path)),
        GoRoute(
          path: '/mangaHome',
          builder: (_, state) {
            final (source, _) = state.extra! as (Source?, bool);
            return Text('${source!.name} ${source.itemType.name}');
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          routerProvider.overrideWithValue(router),
          localScanProvider.overrideWithValue(
            ({bool asked = false}) async => const [],
          ),
          getRepoInfosProvider.overrideWith((_, _) => repository.future),
        ],
        child: MaterialApp.router(
          theme: testTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
          builder: (_, child) => MessageHost(
            child: Consumer(
              builder: (_, ref, _) =>
                  ref.watch(onboardingCompletedStateProvider)
                  ? child!
                  : const OnboardingScreen(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(OnboardingScreen)));

  String page(WidgetTester tester) =>
      tester.widgetList<Text>(find.byType(Text)).first.data!;

  Future<String> skipThrough(WidgetTester tester, List<Manga> titles) async {
    await open(tester, titles);
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();
    return page(tester);
  }

  testWidgets('with nothing added the app opens as it always does', (
    tester,
  ) async {
    expect(await skipThrough(tester, []), '/MangaLibrary');
  });

  testWidgets('a book opened there is in the library the app opens', (
    tester,
  ) async {
    final book = testManga(itemType: ItemType.novel, source: 'local');
    expect(await skipThrough(tester, [book]), '/NovelLibrary');
  });

  testWidgets("a folder's titles, in no library yet, are on the Local page", (
    tester,
  ) async {
    final found = testManga(
      itemType: ItemType.anime,
      source: 'local',
      favorite: false,
      isLocalArchive: true,
    );
    expect(await skipThrough(tester, [found]), 'local anime');
  });

  for (final (outcome, said) in [
    ('added', 'Repository added'),
    ('unreachable', "Couldn't reach the repository. Check your connection."),
  ]) {
    testWidgets('a repository still being read as the app opens is $outcome '
        'then, and a message says so', (tester) async {
      await open(tester);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      final providers = container(tester);
      await tester.enterText(find.byType(TextField), 'https://a.test/r.json');
      await tester.pump();
      await tester.tap(find.text('Add'));
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await pumpUntil(
        tester,
        () => find.byType(OnboardingScreen).evaluate().isEmpty,
        what: 'the app',
      );

      final repo = Repo(name: 'Late', jsonUrl: 'https://a.test/r.json');
      outcome == 'added'
          ? repository.complete((
              repo: repo,
              kinds: {ItemType.anime},
              runsHere: true,
            ))
          : repository.completeError('no such host');
      await pumpUntil(
        tester,
        () => find.text(said).evaluate().isNotEmpty,
        what: 'the message',
      );
      if (outcome == 'added') {
        expect(
          providers
              .read(extensionsRepoStateProvider(ItemType.anime))
              .single
              .name,
          'Late',
        );
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();
        expect(find.text('/browse'), findsOneWidget);
      }
      await unmountAndClose(tester, isar);
    });
  }

  testWidgets('a repository can be taken back, with what it only listed', (
    tester,
  ) async {
    final repo = Repo(name: 'Mine', jsonUrl: 'https://example.invalid/a.json');
    Source source(int id, String code) => Source(
      id: id,
      name: '$id',
      lang: 'en',
      itemType: ItemType.manga,
      isAdded: code.isNotEmpty,
      sourceCode: code,
      repo: repo,
    );
    await open(tester);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    isar.writeTxnSync(
      () => isar.sources.putAllSync([source(1, ''), source(2, 'code')]),
    );
    for (final type in [ItemType.manga, ItemType.anime]) {
      container(tester)
          .read(extensionsRepoStateProvider(type).notifier)
          .set([repo], refresh: false)
          .ignore();
    }
    await pumpUntil(
      tester,
      () => find.text('Manga 2').evaluate().isNotEmpty,
      what: 'what it brings',
    );
    expect(find.text('Continue'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove'));
    await pumpUntil(
      tester,
      () =>
          isar.sources.countSync() == 1 &&
          container(tester).read(readingReposProvider).isEmpty,
      what: 'its listing to go',
    );
    await tester.pumpAndSettle();
    expect(isar.sources.getSync(2), isNotNull);
    expect(find.text('Mine'), findsNothing);
    expect(find.text('Skip for now'), findsOneWidget);
    await handOverQueue(tester);
  });

  testWidgets('each folder added says what it holds, and can be taken back', (
    tester,
  ) async {
    useTestFolders();
    Manga title(String name, ItemType type) => testManga(
      name: name,
      itemType: type,
      source: 'local',
      favorite: false,
      isLocalArchive: true,
      link: 'Comics/$name',
    );
    await open(tester, [
      for (final name in ['Akira', 'Berserk', 'Monster', 'Pluto', 'Vagabond'])
        title(name, ItemType.manga),
      title('Dune', ItemType.novel),
    ]);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    final folders = container(tester).read(localFoldersStateProvider.notifier);
    [
      'Comics',
      'Empty',
      'Share',
      'Cloud',
    ].map((f) => '/a/$f').forEach(folders.add);
    await tester.pump();
    expect(find.text('Scanning the folder'), findsNWidgets(4));

    container(tester)
        .read(localScanReportStateProvider.notifier)
        .set(
          const LocalScanReport(
            folders: [
              FolderReport('Comics', FolderReach.reachable, 6),
              FolderReport('Empty', FolderReach.reachable, 0),
              FolderReport('Share', FolderReach.cantReach, 0),
              FolderReport('Cloud', FolderReach.reachable, 0),
            ],
            unreadable: [
              UnreadableFile(
                path: 'Cloud/Emma.epub',
                title: 'Cloud/Emma.epub',
                reason: UnreadableReason.notDownloaded,
              ),
            ],
          ),
        );
    final comics = find.text(
      '5 manga · 1 novel\nAkira · Berserk · Monster  +3',
    );
    await pumpUntil(tester, () => comics.evaluate().isNotEmpty, what: 'titles');
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing found.'), findsOneWidget);
    expect(find.text("Can't reach"), findsOneWidget);
    expect(find.text('In iCloud\nEmma'), findsOneWidget);

    await tester.tap(comics);
    await tester.pumpAndSettle();
    expect(find.textContaining('Pluto · Vagabond · Dune'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove').first);
    await pumpUntil(
      tester,
      () => find.text('Comics').evaluate().isEmpty,
      what: 'the folder to go',
    );
    expect(isar.mangas.countSync(), 0);
    expect(find.text('Empty'), findsOneWidget);
    await handOverQueue(tester);
  });

  for (final (what, source, repos) in [
    (
      'its repository along',
      'Site',
      [Repo(name: 'Repo', jsonUrl: 'https://example.invalid/a.json')],
    ),
    ('own files alone', 'local', <Repo>[]),
  ]) {
    testWidgets('a backup that brings $what ends in its library, '
        'as its own bar shows it', (tester) async {
      final folder = useTestFolders();
      FlutterSecureStorage.setMockInitialValues({});
      await tester.runAsync(() async {
        isar.writeTxnSync(() {
          isar.settings.putSync(
            Settings()
              ..hideItems = ['/MangaLibrary']
              ..animeExtensionsRepo = repos,
          );
          isar.mangas.putAllSync([
            for (final type in [ItemType.manga, ItemType.anime])
              testManga(itemType: type, source: source),
          ]);
        });
        pickFiles([await writeMangayomiBackupZip(directory: folder.path)]);
        isar.writeTxnSync(isar.clearSync);
      });
      await open(tester);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore a backup'));
      final ok = find.text('OK').hitTestable();
      await pumpUntil(tester, () => ok.evaluate().isNotEmpty, what: 'OK');
      await tester.pumpAndSettle();
      await tester.tap(ok);
      await pumpUntil(
        tester,
        () => find.byType(OnboardingScreen).evaluate().isEmpty,
        what: 'the welcome to end',
      );
      await tester.pumpAndSettle();
      expect(page(tester), '/AnimeLibrary');
      await handOverQueue(tester);
    });
  }
}
