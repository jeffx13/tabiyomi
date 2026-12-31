import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/modules/more/more_screen.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';

void main() {
  setUp(() async {
    useTestFolders();
    await openTestDb();
  });

  Future<void> tracking(WidgetTester tester, String value, String page) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const MoreScreen()),
        for (final path in ['/track', '/manageTrackers'])
          GoRoute(path: path, builder: (_, _) => Text('opened $path')),
      ],
    );
    addTearDown(router.dispose);
    useScreen(tester, const Size(400, 1200));
    await tester.pumpWidget(ProviderScope(child: testRouterApp(router)));
    await pumpUntil(tester, () => find.text(value).evaluate().isNotEmpty);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MoreScreen)),
    );
    await pumpUntil(
      tester,
      () => container.read(readingSummaryProvider).hasValue,
    );
    await tester.tap(find.text('Tracking'));
    await tester.pumpAndSettle();
    expect(find.text('opened $page'), findsOneWidget);
    await unmountAndClose(tester, isar);
  }

  testWidgets('with nothing set up, Tracking leads to signing in', (
    tester,
  ) async {
    await tracking(tester, 'Not set up', '/track');
  });

  testWidgets('Track on this device alone is named', (tester) async {
    isar.writeTxnSync(
      () => isar.trackPreferences.putSync(
        TrackPreference(syncId: TrackerProviders.local.syncId),
      ),
    );
    await tracking(tester, 'Track on this device', '/manageTrackers');
  });
}
