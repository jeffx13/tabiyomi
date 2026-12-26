import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/restore_bottom_padding.dart';

void main() {
  testWidgets('the body gets the navigation bar height back', (tester) async {
    late double seen;
    final probe = Builder(
      builder: (context) {
        seen = MediaQuery.paddingOf(context).bottom;
        return const SizedBox.expand();
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(padding: EdgeInsets.only(bottom: 90)),
          child: Builder(
            builder: (context) => Scaffold(
              body: RestoreBottomPadding(
                bottom: MediaQuery.paddingOf(context).bottom,
                child: probe,
              ),
              bottomNavigationBar: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    expect(seen, 90);
  });
}
