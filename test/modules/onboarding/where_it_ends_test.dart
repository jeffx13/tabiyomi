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
import 'package:mangayomi/services/local_books/file_scanner.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/picked_files.dart';
import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';
import '../../support/titles.dart';

void main() {
  setUp(openTestDb);

  Future<void> open(
    WidgetTester tester, [
    List<Manga> titles = const [],
  ]) async {
    useScreen(tester, const Size(400, 2400));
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
        overrides: [
          routerProvider.overrideWithValue(router),
          localScanProvider.overrideWithValue(
            ({bool asked = false}) async => const [],
          ),
        ],
        child: MaterialApp.router(
          theme: testTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
          builder: (_, child) => Consumer(
            builder: (_, ref, _) => ref.watch(onboardingCompletedStateProvider)
                ? child!
                : const OnboardingScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String page(WidgetTester tester) =>
      tester.widget<Text>(find.byType(Text)).data!;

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

  testWidgets('a backup that brings its repository along ends in its library, '
      'as its own bar shows it', (tester) async {
    final folder = useTestFolders();
    FlutterSecureStorage.setMockInitialValues({});
    await tester.runAsync(() async {
      isar.writeTxnSync(() {
        isar.settings.putSync(
          Settings()
            ..hideItems = ['/MangaLibrary']
            ..animeExtensionsRepo = [
              Repo(name: 'Repo', jsonUrl: 'https://example.invalid/a.json'),
            ],
        );
        isar.mangas.putAllSync([
          for (final type in [ItemType.manga, ItemType.anime])
            testManga(itemType: type, source: 'local'),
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
