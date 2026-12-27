import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/note_sheet.dart';

import '../../support/shots.dart';

void main() {
  testWidgets('the note sheet scrolls to Save with the keyboard up', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(852, 393);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      shotApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => editNote(
              context,
              text: 'A long quoted line. ' * 20,
              note: 'a note ' * 30,
              color: Colors.amber,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.scrollUntilVisible(
      find.text('Save'),
      50,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.getRect(find.text('Save')).bottom, lessThan(393 - 200));
  });
}
