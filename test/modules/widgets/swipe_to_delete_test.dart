import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/widgets/swipe_to_delete.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/test_app.dart';

void main() {
  testWidgets('two taps on the bin delete one line', (tester) async {
    final lines = ['one', 'two', 'three'];
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(
              children: [
                for (final (i, line) in lines.indexed)
                  SwipeToDelete(
                    key: ValueKey(line),
                    onDelete: () => setState(() => lines.removeAt(i)),
                    child: ListTile(title: Text(line)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.drag(find.text('one'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    final bin = tester.getCenter(find.byIcon(Symbols.delete_rounded));
    await tester.tapAt(bin);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tapAt(bin);
    await tester.pumpAndSettle();
    expect(lines, ['two', 'three']);
  });
}
