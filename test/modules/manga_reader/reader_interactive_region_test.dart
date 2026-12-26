import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_interactive_region.dart';

void main() {
  testWidgets(
    'ReaderInteractiveHitTestBlocker yields hit-test to ReaderInteractiveRegion',
    (WidgetTester tester) async {
      bool buttonPressed = false;
      bool overlayTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Center(
                  child: ReaderInteractiveRegion(
                    child: ElevatedButton(
                      onPressed: () {
                        buttonPressed = true;
                      },
                      child: const Text('Retry'),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: ReaderInteractiveHitTestBlocker(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        overlayTapped = true;
                      },
                      child: Container(color: Colors.transparent),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.text('Retry'));
      await tester.pump();

      expect(buttonPressed, isTrue);
      expect(overlayTapped, isFalse);

      await tester.tapAt(const Offset(10, 10));
      await tester.pump();

      expect(overlayTapped, isTrue);
    },
  );
}
