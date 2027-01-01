import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/extension/extension_screen.dart';
import 'package:mangayomi/modules/browse/extension/providers/extensions_provider.dart';
import 'package:mangayomi/services/fetch_item_sources.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/pump_until.dart';
import '../../../support/test_app.dart';
import '../../../support/test_db.dart';

void main() {
  testWidgets('a short list is asked for again when pulled down', (
    tester,
  ) async {
    final db = (await tester.runAsync(openTestDb))!;
    final asked = <bool>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          getExtensionsStreamProvider.overrideWith(
            (_, _) => Stream.value([
              Source(id: 1, name: 'Demo', lang: 'en', isAdded: true),
            ]),
          ),
          fetchItemSourcesListProvider.overrideWith((_, args) async {
            asked.add(args.reFresh);
          }),
        ],
        child: testApp(
          const Scaffold(
            body: ExtensionScreen(query: '', itemType: ItemType.manga),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(asked, [false]);
    await tester.fling(find.text('Demo'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(asked, [false, true]);
    await unmountAndClose(tester, db);
  });
}
