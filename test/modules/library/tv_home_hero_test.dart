import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/tv_home/widgets/tv_home_hero.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  testWidgets('the title in front stays while the remote is on it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(openTestDb);
    final titles = [
      for (final (i, name) in ['First', 'Second'].indexed)
        testManga(id: i + 1, name: name, itemType: ItemType.anime),
    ];
    Future<void> show() => tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(body: TvHomeHero(items: [...titles])),
          theme: testTheme(density: ShioriDensity.tv),
        ),
      ),
    );
    Future<void> later() async {
      for (var second = 0; second < 9; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
    }

    await show();
    expect(find.text('First'), findsOneWidget);
    primaryFocus!.nextFocus();
    await tester.pump();
    await show();
    await later();
    expect(find.text('First'), findsOneWidget);

    primaryFocus!.unfocus();
    await later();
    expect(find.text('Second'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
