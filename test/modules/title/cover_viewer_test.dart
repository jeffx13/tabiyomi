import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/title/widgets/manga_cover_viewer.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_view/photo_view.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

final _cover = MemoryImage(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAZAAAAJYCAAAAABph+9UAAADOklEQVR42u3RMQEAAACCMKMb'
    '3RoeIwJLdVUsACIgQAQEiIAAERAgAiIgQAQEiIAAERAgAiIgQAQEiIAAERAgAiIgQAQEiIAA'
    'ERAgAiIgQAQEiIAAERAgAiIgQAQEiIAAERAgAiIgQAQEiIAAERAgAiIgQAQEiIAAERAgAiIg'
    'QAQEiIAAERAgAiIgQAQEiIAAERAgAgJEQAQEiIAAERAgAgJEQAQEiIAAERAgAgJEQAQEiIAA'
    'ERAgAgJEQAQEiIAAERAgAgJEQAQEiIAAERAgAgJEQAQEiIAAERAgAgJEQAQEiIAAERAgAgJE'
    'QAQEiIAAERAgAgJEQAQEiIAAERAgAgJEQIAIiIAAERAgAgJEQIAIiIAAERAgAgJEQIAIiIAA'
    'ERAgAgJEQIAIiIAAERAgAgJEQIAIiIAAERAgAgJEQIAIiIAAERAgAgJEQIAIiIAAERAgAgJE'
    'QIAIiIAAERAgAgJEQIAIiIAAERAgAgJEQIAICBALgAgIEAEBIiBABASIgAgIEAEBIiBABASI'
    'gAgIEAEBIiBABASIgAgIEAEBIiBABASIgAgIEAEBIiBABASIgAgIEAEBIiBABASIgAgIEAEB'
    'IiBABASIgAgIEAEBIiBABASIgAgIEAEBIiBABASIgAgIEAEBIiBABASIgAAREAEBIiBABASI'
    'gAAREAEBIiBABASIgAAREAEBIiBABASIgAAREAEBIiBABASIgAAREAEBIiBABASIgAAREAEB'
    'IiBABASIgAAREAEBIiBABASIgAAREAEBIiBABASIgAAREAEBIiBABASIgAARECACIiBABASI'
    'gAARECACIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECAC'
    'IiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACIiBABASIgAARECACAsQCIAIC'
    'RECACAgQAQEiIAICRECACAgQAQEiIAICRECACAgQAQEiIAICRECACAgQAQEiIAICRECACAgQ'
    'AQEiIAICRECACAgQAQEiIAICRECACAgQAQEiIAICRECACAgQAQEiIAICRECACAgQAQEiIBpq'
    'ptttJe3uRQAAAABJRU5ErkJggg==',
  ),
);

void main() {
  setUp(openTestDb);

  Future<void> open(WidgetTester tester) async {
    useScreen(tester, const Size(400, 800));
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showMangaCoverViewer(
              context,
              manga: testManga(id: 1, name: 'Title'),
              imageProvider: _cover,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.runAsync(
      () => precacheImage(_cover, tester.element(find.text('open'))),
    );
    await tester.pumpAndSettle();
  }

  final viewer = find.byType(PhotoView);
  const middle = Offset(200, 400);

  testWidgets('pulled down, the cover follows the finger and closes', (
    tester,
  ) async {
    await open(tester);
    final before = tester.getCenter(viewer);
    final finger = await tester.startGesture(middle);
    for (var i = 0; i < 16; i++) {
      await finger.moveBy(const Offset(0, 10));
    }
    await tester.pump();
    expect(tester.getCenter(viewer).dy, greaterThan(before.dy + 80));
    await finger.up();
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
    await unmountAndClose(tester, isar);
  });

  testWidgets('let go early it springs back; a flick closes it', (
    tester,
  ) async {
    await open(tester);
    final before = tester.getCenter(viewer);
    await tester.timedDrag(
      viewer,
      const Offset(0, 60),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(viewer), before);

    await tester.flingFrom(middle, const Offset(0, 60), 1500);
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
    await unmountAndClose(tester, isar);
  });

  testWidgets('zoomed in by two fingers, a drag moves the picture', (
    tester,
  ) async {
    await open(tester);
    final one = await tester.startGesture(middle - const Offset(0, 40));
    final two = await tester.startGesture(middle + const Offset(0, 40));
    for (var i = 0; i < 10; i++) {
      await one.moveBy(const Offset(0, -12));
      await two.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await one.up();
    await two.up();
    await tester.pumpAndSettle();
    expect(viewer, findsOneWidget);

    final picture = find.descendant(of: viewer, matching: find.byType(Image));
    final before = tester.getCenter(picture).dy;
    await tester.timedDragFrom(
      middle,
      const Offset(0, 300),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(viewer, findsOneWidget);
    expect(tester.getCenter(picture).dy, greaterThan(before));
    await unmountAndClose(tester, isar);
  });

  testWidgets('a tap closes it', (tester) async {
    await open(tester);
    await tester.tapAt(middle);
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
    await unmountAndClose(tester, isar);
  });
}
