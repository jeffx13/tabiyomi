import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/player/widgets/temporary_playback_speed_selector.dart';

import '../../support/test_app.dart';

void main() {
  for (final (name, size, insets, scale, speed) in [
    ('landscape', const Size(844, 390), EdgeInsets.zero, 1.0, 2.0),
    (
      'portrait with large text',
      const Size(320, 568),
      const EdgeInsets.only(top: 44, bottom: 34),
      2.0,
      0.25,
    ),
  ]) {
    testWidgets('in $name the speed is centred, clear of the controls and '
        'announced once', (tester) async {
      final semantics = tester.ensureSemantics();
      useScreen(tester, size);

      await tester.pumpWidget(
        _testApp(
          size: size,
          insets: insets,
          speed: speed,
          textScaler: TextScaler.linear(scale),
        ),
      );

      final label = speed == 2 ? '2×' : '0.25×';
      expect(tester.takeException(), isNull);
      expect(find.text(label), findsOneWidget);
      expect(find.bySemanticsLabel('Playback speed: $label'), findsOneWidget);
      final indicator = tester.getRect(
        find.byKey(const ValueKey('temporary-speed-indicator')),
      );
      expect(indicator.center.dx, size.width / 2);
      if (size.width > size.height) {
        expect(indicator.bottom, lessThan(size.height / 2));
      } else {
        expect(indicator.top, greaterThan(size.height / 2));
        expect(
          indicator.bottom,
          size.height -
              insets.bottom -
              TemporaryPlaybackSpeedSelector.portraitBottomClearance,
        );
      }
      semantics.dispose();
    });
  }
}

Widget _testApp({
  required Size size,
  required double speed,
  EdgeInsets insets = EdgeInsets.zero,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  return testApp(
    MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: insets,
        viewPadding: insets,
        textScaler: textScaler,
      ),
      child: Scaffold(
        body: SizedBox.expand(
          child: TemporaryPlaybackSpeedSelector(speed: speed),
        ),
      ),
    ),
  );
}
