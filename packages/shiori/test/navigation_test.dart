import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiori/shiori.dart';

import 'support/host.dart';

void main() {
  group('ShioriSegmentedControl', () {
    testWidgets('marks the selected segment and reports a new choice', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      String? picked;
      await tester.pumpWidget(
        pageHost(
          ShioriSegmentedControl<String>(
            segments: const [
              ShioriSegment(value: 'manga', label: 'Manga'),
              ShioriSegment(value: 'anime', label: 'Anime'),
            ],
            selected: 'manga',
            onSelected: (v) => picked = v,
          ),
        ),
      );
      expect(
        tester.getSemantics(find.text('Manga')),
        isSemantics(isButton: true, isSelected: true, hasSelectedState: true),
      );
      await tester.tap(find.text('Anime'));
      expect(picked, 'anime');
      picked = null;
      await tester.tap(find.text('Manga'));
      expect(picked, isNull);
      handle.dispose();
    });

    testWidgets('the picked segment stands on the chosen ground', (
      tester,
    ) async {
      await tester.pumpWidget(
        pageHost(
          ShioriSegmentedControl<int>(
            segments: const [
              ShioriSegment(value: 0, label: 'A'),
              ShioriSegment(value: 1, label: 'B'),
            ],
            selected: 0,
            onSelected: (_) {},
          ),
        ),
      );
      final pill = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(AnimatedAlign),
          matching: find.byType(DecoratedBox),
        ),
      );
      expect(
        (pill.decoration as BoxDecoration).color,
        testTheme().extension<ShioriTokens>()!.color.chosen,
      );
    });

    testWidgets('one pill slides from the segment left to the one picked', (
      tester,
    ) async {
      Widget control(int selected) => pageHost(
        ShioriSegmentedControl<int>(
          segments: const [
            ShioriSegment(value: 0, label: 'A'),
            ShioriSegment(value: 1, label: 'B'),
            ShioriSegment(value: 2, label: 'C'),
          ],
          selected: selected,
          onSelected: (_) {},
        ),
      );
      double pillX() => tester
          .getCenter(
            find.descendant(
              of: find.byType(AnimatedAlign),
              matching: find.byType(DecoratedBox),
            ),
          )
          .dx;

      await tester.pumpWidget(control(0));
      final atA = pillX();
      expect(atA, closeTo(tester.getCenter(find.text('A')).dx, 1));

      await tester.pumpWidget(control(2));
      await tester.pump(const Duration(milliseconds: 40));
      expect(
        pillX(),
        inExclusiveRange(atA, tester.getCenter(find.text('C')).dx),
      );
      await tester.pumpAndSettle();
      expect(pillX(), closeTo(tester.getCenter(find.text('C')).dx, 1));
    });

    testWidgets('each segment is a full target', (tester) async {
      await tester.pumpWidget(
        pageHost(
          ShioriSegmentedControl<int>(
            segments: const [
              ShioriSegment(value: 0, label: 'A'),
              ShioriSegment(value: 1, label: 'B'),
            ],
            selected: 0,
            onSelected: (_) {},
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(ShioriSegmentedControl<int>)).height,
        greaterThanOrEqualTo(ShioriDensity.phone.minTarget),
      );
    });
  });

  testWidgets('a segment is tapped at the very edge of its track too', (
    tester,
  ) async {
    final taps = <int>[];
    await tester.pumpWidget(
      pageHost(
        ShioriSegmentedControl<int>(
          segments: const [
            ShioriSegment(value: 0, label: 'Manga'),
            ShioriSegment(value: 1, label: 'Anime'),
          ],
          selected: 0,
          onSelected: taps.add,
        ),
      ),
    );
    final track = tester.getRect(find.byType(ShioriSegmentedControl<int>));
    final x = tester.getCenter(find.text('Anime')).dx;
    for (final y in [track.top + 1, track.center.dy, track.bottom - 1]) {
      await tester.tapAt(Offset(x, y));
    }
    expect(taps, [1, 1, 1]);
  });

  testWidgets('a tab bar starts at the margin and scrolls what is too wide', (
    tester,
  ) async {
    const names = ['Playback', 'Subtitles', 'Audio', 'Screen', 'Comments'];
    tester.view
      ..physicalSize = const Size(320, 200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int? tapped;
    await tester.pumpWidget(
      pageHost(
        DefaultTabController(
          length: names.length,
          child: ShioriTabBar(
            onTap: (i) => tapped = i,
            tabs: [for (final name in names) Tab(text: name)],
          ),
        ),
      ),
    );

    expect(tester.getTopLeft(find.text('Playback')).dx, ShioriSpace.s16);
    await tester.drag(find.text('Playback'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Playback')).dx, isNegative);
    await tester.ensureVisible(find.text('Comments'));
    await tester.tap(find.text('Comments'));
    await tester.pumpAndSettle();
    expect(tapped, 4);
  });

  group('page transition', () {
    const child = SizedBox(key: ValueKey('page'));

    Future<Widget> build(WidgetTester tester, MediaQueryData data) async {
      late Widget built;
      await tester.pumpWidget(
        MediaQuery(
          data: data,
          child: Builder(
            builder: (context) {
              built = const ShioriPageTransitionsBuilder().buildTransitions(
                MaterialPageRoute<void>(builder: (_) => child),
                context,
                kAlwaysCompleteAnimation,
                kAlwaysDismissedAnimation,
                child,
              );
              return const SizedBox();
            },
          ),
        ),
      );
      return built;
    }

    testWidgets('slides by default', (tester) async {
      expect(
        await build(tester, const MediaQueryData()),
        isA<ShioriPageTransition>(),
      );
    });

    testWidgets('steps aside when animations are off', (tester) async {
      expect(
        await build(tester, const MediaQueryData(disableAnimations: true)),
        same(child),
      );
    });

    testWidgets('only fades under "Reduce Motion"', (tester) async {
      final built = await build(
        tester,
        const MediaQueryData(reduceMotion: true),
      );

      expect(built, isA<FadeTransition>());
      expect((built as FadeTransition).child, same(child));
    });
  });

  group('ShioriMotion', () {
    Future<BuildContext> contextWith(
      WidgetTester tester,
      MediaQueryData data,
    ) async {
      late BuildContext captured;
      await tester.pumpWidget(
        MediaQuery(
          data: data,
          child: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      return captured;
    }

    testWidgets('keeps the duration by default', (tester) async {
      final context = await contextWith(tester, const MediaQueryData());

      expect(ShioriMotion.reducedOf(context), isFalse);
      expect(
        ShioriMotion.of(context, ShioriMotion.standard),
        ShioriMotion.standard,
      );
    });

    testWidgets('drops it under "Reduce Motion", which is not stillness', (
      tester,
    ) async {
      final context = await contextWith(
        tester,
        const MediaQueryData(reduceMotion: true),
      );

      expect(ShioriMotion.stillOf(context), isFalse);
      expect(ShioriMotion.reducedOf(context), isTrue);
      expect(ShioriMotion.of(context, ShioriMotion.standard), Duration.zero);
    });

    testWidgets('no animation at all is reduced motion too', (tester) async {
      final context = await contextWith(
        tester,
        const MediaQueryData(disableAnimations: true),
      );

      expect(ShioriMotion.stillOf(context), isTrue);
      expect(ShioriMotion.reducedOf(context), isTrue);
    });
  });
}
