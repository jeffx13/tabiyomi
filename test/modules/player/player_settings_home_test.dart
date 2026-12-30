import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/player/widgets/settings/settings_drilldown.dart';
import 'package:mangayomi/modules/player/widgets/unified_settings_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';

void main() {
  testWidgets('boxes, then rows, and the rest behind More settings', (
    tester,
  ) async {
    final autoplay = ValueNotifier(false);
    addTearDown(autoplay.dispose);
    var shared = false;
    DrilldownSection section(
      String label, {
      bool featured = false,
      bool more = false,
    }) => DrilldownSection(
      label: label,
      icon: Icons.tune,
      featured: featured,
      more: more,
      value: featured ? (_, show) => show('1080p') : null,
      contentBuilder: (_) => Text('$label list'),
    );
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: SettingsDrilldown(
            title: 'Settings',
            entries: [
              section('Quality', featured: true),
              section('Fit'),
              DrilldownSection(
                label: 'Autoplay',
                icon: Icons.play_circle,
                toggle: autoplay,
                onToggle: (on) => autoplay.value = on,
              ),
              DrilldownSection(
                label: 'Share',
                icon: Icons.share_outlined,
                onTap: (_) => shared = true,
              ),
              section('Shaders', more: true),
              section('Statistics', more: true),
            ],
            onClose: () {},
          ),
        ),
      ),
    );

    expect(
      tester.getTopLeft(find.text('1080p')).dy,
      lessThan(tester.getTopLeft(find.text('Fit')).dy),
    );
    expect(find.text('Shaders, Statistics'), findsOneWidget);

    await tester.tap(find.text('Autoplay'));
    await tester.pump();
    expect(autoplay.value, isTrue);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

    await tester.tap(find.text('Share'));
    await tester.pump();
    expect(shared, isTrue);
    expect(find.byKey(const ValueKey('home')), findsOneWidget);

    Future<void> tap(Finder what) async {
      await tester.tap(what);
      await tester.pumpAndSettle();
    }

    await tap(find.text('More settings'));
    await tap(find.text('Shaders'));
    expect(find.text('Shaders list'), findsOneWidget);
    await tap(find.byTooltip('Back'));
    expect(find.text('Statistics'), findsOneWidget);
    await tap(find.byTooltip('Back'));
    expect(find.text('Shaders, Statistics'), findsOneWidget);

    await tap(find.text('1080p'));
    expect(find.text('Quality list'), findsOneWidget);
  });

  testWidgets('the buttons on top are alike, with a value or without', (
    tester,
  ) async {
    const names = ['Chapters', 'Text', 'Speed', 'Sleep', 'Lock'];
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: SettingsDrilldown(
            title: 'Settings',
            entries: [
              for (final name in names)
                DrilldownSection(
                  label: name,
                  icon: Icons.tune,
                  featured: true,
                  value: name == 'Text' || name == 'Lock'
                      ? null
                      : (_, show) => show('Off'),
                  onTap: (_) {},
                ),
            ],
            onClose: () {},
          ),
        ),
      ),
    );
    final centers = [
      for (final name in names) tester.getCenter(find.text(name)),
    ];
    expect({for (final at in centers) at.dy}, hasLength(1));
    final steps = [
      for (var i = 1; i < centers.length; i++)
        centers[i].dx - centers[i - 1].dx,
    ];
    expect(steps, everyElement(moreOrLessEquals(steps.first, epsilon: 1)));
    expect({
      for (final icon in find.byIcon(Icons.tune).evaluate())
        tester.getCenter(find.byWidget(icon.widget)).dy,
    }, hasLength(1));
  });

  testWidgets('settings home lays out in a popup that sizes to content', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Center(
            child: IntrinsicWidth(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 300, maxWidth: 360),
                child: SettingsDrilldown(
                  title: 'Settings',
                  entries: [
                    for (final label in ['Quality', 'Audio', 'Subtitles'])
                      DrilldownSection(
                        label: label,
                        icon: Icons.hd,
                        featured: true,
                        value: (_, show) => show('value'),
                        contentBuilder: (_) => const SizedBox(),
                      ),
                    DrilldownSection(
                      label: 'Fit',
                      icon: Icons.aspect_ratio,
                      contentBuilder: (_) => const SizedBox(),
                    ),
                  ],
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Subtitles'), findsOneWidget);
  });

  testWidgets("a computer's menu shows its rows neither grey nor flush", (
    tester,
  ) async {
    late BuildContext anchor;
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Builder(
            builder: (context) {
              anchor = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    unawaited(
      showDesktopPlayerSettingsMenu(
        anchor,
        title: 'Settings',
        entries: [
          DrilldownSection(
            label: 'Fit',
            icon: Icons.aspect_ratio,
            contentBuilder: (_) => const SizedBox(),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.byIcon(Icons.aspect_ratio)).dx -
          tester.getTopLeft(find.byType(SettingsDrilldown)).dx,
      greaterThanOrEqualTo(16),
    );
    final words = tester.widget<RichText>(
      find.descendant(of: find.text('Fit'), matching: find.byType(RichText)),
    );
    expect(words.text.style!.color!.a, 1);
  });
}
