import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/player/widgets/settings/settings_drilldown.dart';
import 'package:mangayomi/modules/player/widgets/settings/settings_rows.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/test_app.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool pickReturnsHome,
    Object? opened,
    required VoidCallback onClose,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: testTheme(),
      home: Scaffold(
        body: SettingsDrilldown(
          title: 'Settings',
          opened: opened,
          pickReturnsHome: pickReturnsHome,
          onClose: onClose,
          entries: [
            DrilldownSection(
              id: 'speed',
              label: 'Speed',
              icon: Symbols.speed_rounded,
              contentBuilder: (context) => SettingsOptionRow(
                label: '2x',
                selected: false,
                onTap: SettingsDrilldownScope.of(context)!.done,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  testWidgets('a pick goes back to the list when asked to', (tester) async {
    var closed = false;
    await pump(tester, pickReturnsHome: true, onClose: () => closed = true);
    await tester.tap(find.text('Speed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2x'));
    await tester.pumpAndSettle();

    expect(closed, isFalse);
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('2x'), findsNothing);
  });

  testWidgets('a pick closes otherwise, and from a direct shortcut', (
    tester,
  ) async {
    var closed = 0;
    await pump(tester, pickReturnsHome: false, onClose: () => closed++);
    await tester.tap(find.text('Speed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2x'));
    expect(closed, 1);

    await pump(
      tester,
      pickReturnsHome: true,
      opened: 'speed',
      onClose: () => closed++,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('2x'));
    expect(closed, 2);
  });

  testWidgets('a long section slides out where it was scrolled to', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: testTheme(),
        home: Scaffold(
          body: SettingsDrilldown(
            title: 'Settings',
            onClose: () {},
            entries: [
              DrilldownSection(
                id: 'long',
                label: 'Long',
                icon: Symbols.speed_rounded,
                contentBuilder: (_) => Column(
                  children: [
                    for (var i = 0; i < 40; i++)
                      SettingsOptionRow(
                        label: 'Row $i',
                        selected: false,
                        onTap: () {},
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Long'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Row 5'), const Offset(0, -200));
    await tester.pumpAndSettle();
    final at = tester.getTopLeft(find.text('Row 8')).dy;
    await tester.tap(find.byType(BackButtonIcon));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getTopLeft(find.text('Row 8')).dy, at);
    await tester.pumpAndSettle();
    expect(find.text('Row 8'), findsNothing);
  });

  testWidgets('option rows and steppers are named for a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final delay = TextEditingController(text: '0');
    addTearDown(delay.dispose);
    final typed = <String>[];
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Column(
            children: [
              SettingsOptionRow(label: 'Auto', selected: true, onTap: () {}),
              SettingsOptionRow(label: '1080p', selected: false, onTap: () {}),
              SettingsStepperRow(
                label: 'Delay',
                controller: delay,
                onDecrement: () {},
                onIncrement: () {},
                onTyped: typed.add,
              ),
            ],
          ),
        ),
      ),
    );

    final auto = tester.getSemantics(find.text('Auto')).getSemanticsData();
    final other = tester.getSemantics(find.text('1080p')).getSemanticsData();
    expect(auto.flagsCollection.isSelected, Tristate.isTrue);
    expect(other.flagsCollection.isSelected, Tristate.isFalse);
    expect(find.bySemanticsLabel('Decrease Delay'), findsOneWidget);
    expect(find.bySemanticsLabel('Increase Delay'), findsOneWidget);
    expect(
      tester.getSize(find.byType(InkWell).last).shortestSide,
      greaterThanOrEqualTo(44),
    );

    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.tap(find.text('1080p'));
    await tester.pump();
    expect(typed, isEmpty, reason: 'nothing was typed');
    await tester.enterText(find.byType(TextField), '1.5');
    await tester.tap(find.text('1080p'));
    await tester.pump();
    expect(typed, ['1.5']);
    handle.dispose();
  });
}
