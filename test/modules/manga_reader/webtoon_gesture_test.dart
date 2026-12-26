import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/manga_reader/widgets/strip_zoom.dart';

import '../../support/test_db.dart';

void main() {
  testWidgets(
    'zoomed webtoon leaves small pointer jitter available to double tap',
    (tester) async {
      var doubleTapCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: <Type, GestureRecognizerFactory>{
                WebtoonScaleGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      WebtoonScaleGestureRecognizer
                    >(() => WebtoonScaleGestureRecognizer(), (instance) {
                      instance.canPanCallback = () => true;
                      instance.onStart = (_) {};
                    }),
                DoubleTapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      DoubleTapGestureRecognizer
                    >(() => DoubleTapGestureRecognizer(), (instance) {
                      instance.onDoubleTap = () => doubleTapCount++;
                    }),
              },
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );

      Future<void> jitteryTap() async {
        final gesture = await tester.startGesture(const Offset(200, 200));
        await gesture.moveBy(const Offset(1, 0));
        await gesture.up();
      }

      await jitteryTap();
      await tester.pump(const Duration(milliseconds: 40));
      await jitteryTap();
      await tester.pump();

      expect(doubleTapCount, 1);
      await tester.pump(kDoubleTapTimeout);
    },
  );

  testWidgets('the finger of a double tap that stays down zooms the strip, '
      'up in and down out again', (tester) async {
    await tester.runAsync(openTestDb);
    final list = ScrollController();
    addTearDown(list.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: StripZoom(
            scrollController: list,
            scrollDirection: Axis.vertical,
            reverse: false,
            zoomOutDisabled: true,
            doubleTapZoomEnabled: true,
            onUserScroll: () {},
            child: ListView(
              controller: list,
              children: [
                for (var i = 0; i < 20; i++) const SizedBox(height: 300),
              ],
            ),
          ),
        ),
      ),
    );
    double scale() => tester
        .widget<Transform>(
          find
              .descendant(
                of: find.byType(StripZoom),
                matching: find.byType(Transform),
              )
              .first,
        )
        .transform
        .getMaxScaleOnAxis();
    Future<void> tapAndDrag(double dy) async {
      const at = Offset(200, 300);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 80));
      final finger = await tester.startGesture(at);
      for (var i = 0; i < 20; i++) {
        await finger.moveBy(Offset(0, dy / 20));
        await tester.pump();
      }
      await finger.up();
      await tester.pumpAndSettle();
    }

    await tapAndDrag(-200);
    expect(scale(), greaterThan(1.3));
    expect(list.offset, 0);
    await tapAndDrag(280);
    expect(scale(), 1);
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    expect(list.offset, greaterThan(100));
    await tester.pumpAndSettle(kDoubleTapTimeout);
  });

  group('a drag over a webtoon page', () {
    late int panUpdates;
    late int listDrags;

    Future<void> pumpPage(WidgetTester tester, {required bool zoomed}) async {
      panUpdates = 0;
      listDrags = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: <Type, GestureRecognizerFactory>{
              VerticalDragGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    VerticalDragGestureRecognizer
                  >(() => VerticalDragGestureRecognizer(), (instance) {
                    instance.onUpdate = (_) => listDrags++;
                  }),
            },
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: <Type, GestureRecognizerFactory>{
                WebtoonScaleGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      WebtoonScaleGestureRecognizer
                    >(() => WebtoonScaleGestureRecognizer(), (instance) {
                      instance.canPanCallback = () => zoomed;
                      instance.onUpdate = (_) => panUpdates++;
                    }),
              },
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
    }

    Future<void> diagonalDrag(WidgetTester tester) async {
      final gesture = await tester.startGesture(const Offset(200, 300));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(6, 8));
        await tester.pump();
      }
      await gesture.up();
    }

    testWidgets('pans a zoomed page instead of scrolling the list', (
      tester,
    ) async {
      await pumpPage(tester, zoomed: true);
      await diagonalDrag(tester);

      expect(panUpdates, greaterThan(0));
      expect(listDrags, 0);
    });

    testWidgets('scrolls the list when the page is not zoomed', (tester) async {
      await pumpPage(tester, zoomed: false);
      await diagonalDrag(tester);

      expect(listDrags, greaterThan(0));
      expect(panUpdates, 0);
    });
  });
}
