import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/player/providers/state_provider.dart';
import 'package:mangayomi/modules/player/widgets/settings/settings_rows.dart';
import 'package:mangayomi/modules/player/widgets/subtitle_setting_widget.dart';
import 'package:mangayomi/modules/settings/appearance/widgets/own_color_sheet.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

enum _Part { text, border, background }

PlayerSubtitleSettings changedSubtitleSettings(
  PlayerSubtitleSettings settings,
  Map<String, Object> changes,
) => PlayerSubtitleSettings.fromJson({...settings.toJson(), ...changes});

class SubtitleColorEditor extends ConsumerWidget {
  const SubtitleColorEditor({super.key});

  // shiori-file: subtitle color choices
  static const _ready = [
    Color(0xFFFFFFFF),
    Color(0xFFFFEB3B),
    Color(0xFF00E5FF),
    Color(0xFF69F0AE),
    Color(0xFFFFAB40),
    Color(0xFF000000),
  ];

  static const _backgroundAlpha = 180 / 255;

  static Color _colorOf(PlayerSubtitleSettings settings, _Part part) {
    final json = settings.toJson();
    int channel(String name) => json['${part.name}Color$name'] as int;
    return Color.fromARGB(
      channel('A'),
      channel('R'),
      channel('G'),
      channel('B'),
    );
  }

  static double _roomOf(
    BuildContext context,
    Iterable<String> names,
    TextStyle style,
  ) {
    var room = 0.0;
    for (final name in names) {
      final painter = TextPainter(
        text: TextSpan(
          text: name,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      room = math.max(
        room,
        math.max(
          painter.minIntrinsicWidth,
          math.min(painter.maxIntrinsicWidth, 80),
        ),
      );
      painter.dispose();
    }
    return room;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(subtitleSettingsStateProvider);
    final l10n = context.l10n;
    final tokens = context.shiori;
    final titles = {
      _Part.text: l10n.text,
      _Part.border: l10n.border,
      _Part.background: l10n.background,
    };
    final titleStyle = tokens.text.row.copyWith(color: tokens.color.fg);
    final names = [
      l10n.white,
      l10n.color_yellow,
      l10n.color_cyan,
      l10n.color_green,
      l10n.color_orange,
      l10n.black,
    ];

    void set(_Part part, Color color, {bool end = true}) {
      final argb = color.toARGB32();
      ref
          .read(subtitleSettingsStateProvider.notifier)
          .set(
            changedSubtitleSettings(ref.read(subtitleSettingsStateProvider), {
              '${part.name}ColorA': argb >> 24 & 0xff,
              '${part.name}ColorR': argb >> 16 & 0xff,
              '${part.name}ColorG': argb >> 8 & 0xff,
              '${part.name}ColorB': argb & 0xff,
            }),
            end,
          );
    }

    Widget line(_Part part, {required bool beside, required double cell}) {
      final title = ExcludeSemantics(
        child: Text(titles[part]!, style: titleStyle),
      );
      final now = _colorOf(settings, part);
      final none = part != _Part.text && now.a == 0;
      final solid = now.withValues(alpha: 1);
      final own = !none && !_ready.contains(solid);
      final ready = part == _Part.background ? _backgroundAlpha : 1.0;
      final swatches = [
        if (part != _Part.text)
          _Swatch(
            name: l10n.outline_none,
            chosen: none,
            onTap: () => set(part, now.withValues(alpha: 0)),
          ),
        for (final (i, color) in _ready.indexed)
          _Swatch(
            name: names[i],
            color: color,
            chosen: !none && solid == color,
            onTap: () => set(part, color.withValues(alpha: ready)),
          ),
        _Swatch(
          name: l10n.own_color,
          color: own ? solid : null,
          own: true,
          chosen: own,
          onTap: () async {
            final picked = await showOwnColorSheet(
              context,
              none ? _ready.first.withValues(alpha: ready) : now,
              over: (color) => SubtitlePreview(
                settings: changedSubtitleSettings(settings, {
                  '${part.name}ColorA': (color.a * 255).round(),
                  '${part.name}ColorR': (color.r * 255).round(),
                  '${part.name}ColorG': (color.g * 255).round(),
                  '${part.name}ColorB': (color.b * 255).round(),
                }),
              ),
            );
            if (picked != null) set(part, picked);
          },
        ),
      ];
      final line = Wrap(
        children: [
          for (final swatch in swatches)
            SizedBox(
              width: cell,
              height: tokens.density.minTarget,
              child: swatch,
            ),
        ],
      );
      return Semantics(
        container: true,
        label: titles[part],
        explicitChildNodes: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (beside)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: ShioriSpace.s16,
                  end: ShioriSpace.s8,
                ),
                child: Row(
                  spacing: ShioriSpace.s8,
                  children: [
                    Expanded(child: title),
                    line,
                  ],
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  ShioriSpace.s16,
                  ShioriSpace.s8,
                  ShioriSpace.s16,
                  0,
                ),
                child: title,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s8),
                child: line,
              ),
            ],
            if (part == _Part.background && !none)
              ShioriSliderRow(
                inline: true,
                title: l10n.color_opacity,
                value: (now.a * 100).clamp(5, 100),
                min: 5,
                max: 100,
                divisions: 19,
                valueLabel: (v) => '${v.round()}%',
                onChanged: (v) =>
                    set(part, now.withValues(alpha: v / 100), end: false),
                onChangeEnd: (v) => set(part, now.withValues(alpha: v / 100)),
              ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionLabel(l10n.color),
        LayoutBuilder(
          builder: (context, box) {
            const count = 8;
            final target = tokens.density.minTarget;
            const margins = ShioriSpace.s16 + ShioriSpace.s8 + ShioriSpace.s8;
            final name = _roomOf(context, titles.values, titleStyle);
            final besideName = (box.maxWidth - margins - name) / count;
            final beside = besideName >= _Swatch.widthOf(tokens) + 2;
            final under = (box.maxWidth - ShioriSpace.s16) / count;
            final cell = beside
                ? besideName
                : under < 40
                ? target
                : under;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final part in _Part.values)
                  line(part, beside: beside, cell: math.min(cell, target)),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.name,
    required this.chosen,
    required this.onTap,
    this.color,
    this.own = false,
  });

  final String name;
  final Color? color;
  final bool own;
  final bool chosen;
  final VoidCallback onTap;

  static double widthOf(ShioriTokens tokens) => tokens.scaled(32);

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final color = this.color;
    return Tooltip(
      message: name,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: chosen,
        label: name,
        excludeSemantics: true,
        onTap: onTap,
        child: InkResponse(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.expand(
            child: Center(
              child: Container(
                width: widthOf(tokens),
                height: widthOf(tokens),
                padding: const EdgeInsets.all(ShioriSpace.s4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: chosen ? tokens.color.fg : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    gradient: own && color == null
                        ? SweepGradient(
                            colors: [
                              for (var hue = 0.0; hue <= 360; hue += 60)
                                HSLColor.fromAHSL(
                                  1,
                                  hue % 360,
                                  0.75,
                                  0.6,
                                ).toColor(),
                            ],
                          )
                        : null,
                    border: Border.all(color: tokens.color.hairline),
                  ),
                  child: switch ((own, color)) {
                    (true, null) => const Icon(
                      Symbols.add_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                    (false, null) => Icon(
                      Symbols.close_rounded,
                      size: 18,
                      color: tokens.color.fgMuted,
                    ),
                    _ => null,
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
