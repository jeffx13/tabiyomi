import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/main_view/widgets/mode_pills.dart';
import 'package:mangayomi/modules/widgets/still_while_hidden.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/router/pages.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';
import '../../support/test_db.dart';

void main() {
  setUp(() async {
    await openTestDb();
    isar.writeTxnSync(
      () => isar.settings.putSync(
        Settings()
          ..id = 227
          ..incognitoMode = true,
      ),
    );
  });

  testWidgets('every page has the pills but the readers and the player', (
    tester,
  ) async {
    late GoRouter router;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [routerProvider.overrideWith(appRouter)],
        child: Consumer(
          builder: (context, ref, _) {
            router = ref.watch(routerProvider);
            return const SizedBox();
          },
        ),
      ),
    );
    final context = tester.element(find.byType(SizedBox));
    Widget page(String name, Object extra) {
      final route = router.configuration.routes.whereType<GoRoute>().firstWhere(
        (route) => route.name == name,
      );
      final state = GoRouterState(
        router.configuration,
        uri: Uri.parse('/$name'),
        matchedLocation: '/$name',
        fullPath: '/$name',
        pathParameters: const {},
        extra: extra,
        pageKey: ValueKey(name),
      );
      return (route.pageBuilder!(context, state) as MaterialPage).child;
    }

    bool pills(Widget page) =>
        page is StillWhileHidden && page.child is UnderModePills;
    expect(pills(page('ExtensionLang', ItemType.manga)), isTrue);
    for (final name in [
      'mangaReaderView',
      'novelReaderView',
      'animePlayerView',
    ]) {
      expect(pills(page(name, 1)), isFalse, reason: name);
    }
  });

  testWidgets('a tap on a pill ends its mode, with Undo', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.padding = const FakeViewPadding(top: 59);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: MessageHost.over,
          theme: testTheme(brightness: Brightness.dark),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: Consumer(
                builder: (context, ref, _) => ModePills(
                  downloadedOnly: false,
                  incognito: ref.watch(incognitoModeStateProvider),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(ModePills));
    final l10n = AppLocalizations.of(context)!;
    bool on() =>
        ProviderScope.containerOf(context).read(incognitoModeStateProvider);

    await tester.tapAt(const Offset(196, 20));
    await tester.pumpAndSettle();
    expect(on(), isTrue);

    await tester.tap(find.text(l10n.incognito));
    await tester.pumpAndSettle();
    expect(on(), isFalse);
    expect(
      find.text(l10n.mode_turned_off(l10n.incognito_mode)),
      findsOneWidget,
    );

    await tester.tap(find.text(l10n.undo));
    await tester.pumpAndSettle();
    expect(on(), isTrue);
    BotToast.cleanAll();
    await tester.pumpAndSettle();
  });
}
