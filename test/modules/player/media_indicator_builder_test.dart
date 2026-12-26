import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/player/widgets/indicator_builder.dart';
import 'package:shiori/shiori.dart';

import '../../support/test_app.dart';

void main() {
  testWidgets('places a phone gauge on the side its swipe is on', (
    tester,
  ) async {
    const size = Size(390, 844);
    const insets = EdgeInsets.only(top: 47, bottom: 34);
    useScreen(tester, size);

    for (final isVolume in [true, false]) {
      final value = ValueNotifier(0.5);
      await tester.pumpWidget(
        _testApp(
          size: size,
          insets: insets,
          child: MediaIndicatorBuilder(
            value: value,
            isVolumeIndicator: isVolume,
            adaptiveMobilePlacement: true,
            showAtZero: true,
          ),
        ),
      );

      final indicator = find.byKey(
        ValueKey(
          isVolume ? 'volume-indicator-card' : 'brightness-indicator-card',
        ),
      );
      expect(find.byType(ShioriGestureGauge), findsOneWidget);
      final center = tester.getCenter(indicator);
      expect(center.dx > size.width / 2, isVolume);
      expect(center.dy, closeTo(size.height / 2, 1));
      expect(find.text('50'), findsOneWidget);

      value.value = 0;
      await tester.pump();
      expect(indicator, findsOneWidget);

      value.dispose();
    }
  });

  testWidgets('preserves the existing desktop placement by default', (
    tester,
  ) async {
    const size = Size(390, 844);
    useScreen(tester, size);
    final value = ValueNotifier(0.5);
    addTearDown(value.dispose);

    await tester.pumpWidget(
      _testApp(
        size: size,
        child: MediaIndicatorBuilder(value: value, isVolumeIndicator: true),
      ),
    );

    final indicator = find.byKey(const ValueKey('volume-indicator-card'));
    expect(tester.getTopLeft(indicator).dy, 80);
  });

  testWidgets('keeps a shorter gauge in landscape', (tester) async {
    final value = ValueNotifier(0.5);
    addTearDown(value.dispose);
    Future<double> heightOn(Size size) async {
      useScreen(tester, size);
      await tester.pumpWidget(
        _testApp(
          size: size,
          child: MediaIndicatorBuilder(
            value: value,
            isVolumeIndicator: true,
            adaptiveMobilePlacement: true,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      return tester
          .getSize(find.byKey(const ValueKey('volume-indicator-card')))
          .height;
    }

    final portrait = await heightOn(const Size(320, 568));
    expect(await heightOn(const Size(568, 320)), lessThan(portrait));
  });
}

Widget _testApp({
  required Size size,
  required Widget child,
  EdgeInsets insets = EdgeInsets.zero,
}) {
  return testApp(
    MediaQuery(
      data: MediaQueryData(size: size, padding: insets, viewPadding: insets),
      child: Scaffold(body: child),
    ),
  );
}
