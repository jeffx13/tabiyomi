import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/player/widgets/picture_panel.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/test_app.dart';

void main() {
  testWidgets('beside a notch every row of the panel begins in one line', (
    tester,
  ) async {
    debugPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugPlatformOverride = null);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(852, 393)
      ..padding = const FakeViewPadding(left: 59, right: 59)
      ..viewPadding = const FakeViewPadding(left: 59, right: 59);
    addTearDown(tester.view.reset);
    final room = ValueNotifier(PanelRoom.zero);
    addTearDown(room.dispose);
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPicturePanel(
              context,
              room: room,
              child: PicturePanel(
                title: 'Look',
                children: [
                  ShioriSwitchRow(
                    title: 'Switch',
                    value: true,
                    onChanged: (_) {},
                  ),
                ],
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Switch')).dx,
      tester.getTopLeft(find.text('Look')).dx,
    );
    expect(room.value.end, greaterThan(59 + 300));
  });
}
