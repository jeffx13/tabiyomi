import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/platform_utils.dart';

void main() {
  const reserved = 90.0;

  testWidgets("the floating bar's room follows the shell toggle", (
    tester,
  ) async {
    var inset = -1.0;

    Future<void> pumpProbe(bool enabled) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: reserved),
          ),
          child: FloatingNavigationScope(
            enabled: enabled,
            child: Builder(
              builder: (context) {
                inset = pageBottomInsets(context).bottom;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
    }

    await pumpProbe(false);
    expect(inset, reserved);

    await pumpProbe(true);
    expect(inset, reserved + 8);
  });

  testWidgets('a page leaves the system bar room below its last row', (
    tester,
  ) async {
    late EdgeInsets insets;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.only(bottom: reserved)),
        child: Builder(
          builder: (context) {
            insets = pageInsets(context);
            return const SizedBox();
          },
        ),
      ),
    );

    expect(insets, const EdgeInsets.only(bottom: reserved));
  });
}
