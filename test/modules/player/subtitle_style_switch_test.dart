import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/player/widgets/player_settings_sections.dart';
import 'package:mangayomi/modules/player/widgets/subtitle_color_editor.dart';
import 'package:mangayomi/modules/player/widgets/subtitle_setting_widget.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:shiori/shiori.dart';

import '../../support/pump_until.dart';
import '../../support/shots.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';

void main() {
  setUp(openTestDb);

  Future<void> pump(
    WidgetTester tester, {
    required bool useLibass,
    double width = 800,
  }) async {
    useScreen(tester, Size(width, 2400));
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: SingleChildScrollView(
              child: AppearanceSectionWidget(
                useLibass: useLibass,
                hasSubtitleTrack: true,
              ),
            ),
          ),
          theme: testTheme(brightness: Brightness.dark),
        ),
      ),
    );
  }

  final controls = find.byType(SubtitleColorEditor);

  Finder swatches(String name) =>
      find.byWidgetPredicate((w) => w is Tooltip && w.message == name);

  testWidgets('the style is offered only while it is in use', (tester) async {
    await pump(tester, useLibass: true);
    expect(find.text('Use my subtitle style'), findsOneWidget);
    expect(find.byType(SubtitlePreview), findsNothing);
    expect(controls, findsNothing);

    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(find.byType(SubtitlePreview), findsOneWidget);
    expect(controls, findsOneWidget);

    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(controls, findsNothing);

    await handOverQueue(tester);
  });

  testWidgets('a ready-made color changes only the color being edited', (
    tester,
  ) async {
    await pump(tester, useLibass: false);
    await tester.tap(swatches('Yellow').at(2));
    await tester.pump();
    await handOverQueue(tester);

    final kept = settingsRepository.current.playerSubtitleSettings!;
    expect(
      [
        kept.backgroundColorA,
        kept.backgroundColorR,
        kept.backgroundColorG,
        kept.backgroundColorB,
      ],
      [180, 255, 235, 59],
    );
    expect(
      [kept.textColorR, kept.textColorG, kept.textColorB],
      [255, 255, 255],
    );
  });

  testWidgets('the colors stand beside their name on a phone, under it beside '
      'a video on its side', (tester) async {
    await tester.runAsync(loadShotFonts);
    for (final (width, beside) in const [(393.0, true), (299.0, false)]) {
      await pump(tester, useLibass: false, width: width);
      for (final (part, name) in const [
        'Text',
        'Border',
        'Background',
      ].indexed) {
        final words = tester.getRect(find.text(name));
        final black = tester.getRect(swatches('Black').at(part));
        expect(words.bottom <= black.top, !beside, reason: '$name at $width');
        expect(black.right, lessThanOrEqualTo(width - ShioriSpace.s8));
        final first = tester.getRect(
          swatches(part == 0 ? 'White' : 'None').at(part == 0 ? 0 : part - 1),
        );
        if (beside) expect(words.right, lessThan(first.left));
      }
    }
  });

  testWidgets('without libass there is no switch and the style stays open', (
    tester,
  ) async {
    await pump(tester, useLibass: false);
    expect(find.text('Use my subtitle style'), findsNothing);
    expect(controls, findsOneWidget);
  });
}
