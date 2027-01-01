import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/migration/mass_migration_preview_screen.dart';
import 'package:mangayomi/modules/migration/models/mass_migration_models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  setUpAll(openTestDb);

  testWidgets('a tap picks a title and a long press the titles up to it', (
    tester,
  ) async {
    final titles = [
      for (final (i, name) in ['One', 'Two', 'Three'].indexed)
        testManga(id: i + 1, name: name),
    ];
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          MassMigrationPreviewScreen(
            groups: [
              MassMigrationSourceGroup(
                sourceName: 'Old',
                itemType: ItemType.manga,
                items: titles,
              ),
            ],
          ),
        ),
      ),
    );
    int picked() => tester
        .widgetList<ShioriListRow>(find.byType(ShioriListRow))
        .where((row) => row.selected)
        .length;
    expect(picked(), 3);

    await tester.tap(find.byTooltip('Deselect all'));
    await tester.pump();
    expect(picked(), 0);
    expect(
      tester.widget<ShioriButton>(find.byType(ShioriButton)).onPressed,
      isNull,
    );

    await tester.tap(find.text('One'));
    await tester.pump();
    expect(picked(), 1);
    await tester.longPress(find.text('Three'));
    await tester.pump();
    expect(picked(), 3);
  });

  testWidgets(
    'titles of several sources stand under the name of theirs, and one '
    'button takes or leaves all of one',
    (tester) async {
      useScreen(tester, const Size(800, 2400));
      Manga of(int id, String source, String lang) =>
          testManga(id: id, name: 'Title $id', source: source)..lang = lang;
      await tester.pumpWidget(
        ProviderScope(
          child: testApp(
            MassMigrationPreviewScreen(
              groups: buildMassMigrationSourceGroups(
                itemType: ItemType.manga,
                selectedMangas: [
                  of(1, 'Zeta', 'en'),
                  of(2, 'Alpha', 'en'),
                  of(3, 'Alpha', 'fr'),
                  of(4, 'local', ''),
                  of(5, 'Alpha', 'en'),
                ],
              ),
            ),
          ),
        ),
      );
      List<String?> picked() => [
        for (final row in tester.widgetList<ShioriListRow>(
          find.byType(ShioriListRow),
        ))
          if (row.selected) row.title,
      ];
      double top(String text) => tester.getTopLeft(find.text(text)).dy;

      final heads = [
        for (final name in ['English · 2 selected', 'Français · 1 selected'])
          top(name),
        top('Own files'),
        top('Zeta'),
      ];
      expect(heads, orderedEquals([...heads]..sort()));
      expect(picked(), hasLength(5));

      await tester.tap(find.byTooltip('Deselect all · Zeta'));
      await tester.pump();
      expect(picked(), ['Title 2', 'Title 5', 'Title 3', 'Title 4']);
      await tester.tap(find.byTooltip('Select all · Zeta'));
      await tester.pump();
      expect(picked(), hasLength(5));
    },
  );

  testWidgets('its button stands above the floating tabs', (tester) async {
    useScreen(tester, const Size(400, 800));
    tester.view.padding = const FakeViewPadding(bottom: 100);
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          MassMigrationPreviewScreen(
            groups: [
              MassMigrationSourceGroup(
                sourceName: 'Old',
                itemType: ItemType.manga,
                items: [testManga(id: 1)],
              ),
            ],
          ),
        ),
      ),
    );
    expect(
      tester.getBottomLeft(find.byType(ShioriButton)).dy,
      lessThanOrEqualTo(700),
    );
  });

  testWidgets('long names do not cut off the chapter count', (tester) async {
    final title = testManga(
      id: 1,
      author:
          'An author with a name far too long to fit on one line of a phone',
    );
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          MassMigrationPreviewScreen(
            groups: [
              MassMigrationSourceGroup(
                sourceName: 'Old',
                itemType: ItemType.manga,
                items: [title],
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('0 chapters'), findsOneWidget);
  });
}
