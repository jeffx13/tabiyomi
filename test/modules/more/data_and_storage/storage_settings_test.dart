import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/downloads/downloads_part.dart';
import 'package:mangayomi/modules/more/data_and_storage/create_backup.dart';
import 'package:mangayomi/modules/more/data_and_storage/data_and_storage.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/storage_settings.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../../support/pump_until.dart';
import '../../../support/test_app.dart';
import '../../../support/test_db.dart';
import '../../../support/test_paths.dart';

void main() {
  setUp(() async {
    useTestFolders();
    await openTestDb();
  });

  Future<void> show(
    WidgetTester tester,
    Widget rows,
    String path,
    Widget Function(Object? extra) page,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(body: SingleChildScrollView(child: rows)),
        ),
        GoRoute(path: path, builder: (_, state) => page(state.extra)),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(child: testRouterApp(router)));
  }

  testWidgets('Downloads opens what is on the device', (tester) async {
    await show(
      tester,
      const StorageSettings(),
      '/downloadQueue',
      (extra) => Text('opened at $extra'),
    );
    await tester.tap(find.text('Downloads'));
    await tester.pumpAndSettle();
    expect(find.text('opened at ${DownloadsPart.kept}'), findsOneWidget);
    await unmountAndClose(tester, isar);
  });

  testWidgets('Change is only about what goes into a backup', (tester) async {
    await show(
      tester,
      const BackupSettings(),
      '/createBackup',
      (extra) => CreateBackup(choiceOnly: extra as bool? ?? false),
    );
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(find.text('Backup contents'), findsOneWidget);
    expect(find.text('Keys and sign-ins'), findsOneWidget);
    expect(find.byType(ShioriButton), findsNothing);
    await unmountAndClose(tester, isar);
  });
}
