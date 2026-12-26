import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/main.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/onboarding/onboarding_screen.dart';
import 'package:mangayomi/modules/onboarding/providers/onboarding_state_provider.dart';
import 'package:mangayomi/router/router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  setUp(openTestDb);

  Future<String> skipThrough(WidgetTester tester, List<Manga> titles) async {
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
        overrides: [routerProvider.overrideWithValue(router)],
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
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();
    return tester.widget<Text>(find.byType(Text)).data!;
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
}
