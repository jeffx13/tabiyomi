import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/sources/sources_filter_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';

void main() {
  late Isar db;
  setUp(() async => db = await openTestDb());

  testWidgets('a switched-off language keeps its sources in sight, one of '
      'which can go on alone', (tester) async {
    db.writeTxnSync(
      () => db.sources.putAllSync([
        for (final (id, name) in [(1, 'First'), (2, 'Second')])
          Source(
            id: id,
            name: name,
            lang: 'en',
            isAdded: true,
            isActive: true,
            sourceCode: 'code',
            itemType: ItemType.manga,
          ),
      ]),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          const SourcesFilterScreen(itemType: ItemType.manga),
          theme: testTheme(brightness: Brightness.dark),
        ),
      ),
    );
    await pumpUntil(tester, () => find.text('First').evaluate().isNotEmpty);
    List<bool?> on() => [
      for (final id in [1, 2]) db.sources.getSync(id)!.isActive,
    ];

    await tester.tap(find.byType(Switch));
    await pumpUntil(
      tester,
      () => tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .every((row) => row.value == false),
    );
    expect(on(), [false, false]);
    await tester.tap(find.text('First'));
    await pumpUntil(tester, () => on().first ?? false);
    expect(on(), [true, false]);
    await unmountAndClose(tester, db);
  });
}
