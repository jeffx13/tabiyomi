import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/player/providers/state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

enum SubtitleColorTarget { text, border, background }

PlayerSubtitleSettings changedSubtitleSettings(
  PlayerSubtitleSettings settings,
  Map<String, Object> changes,
) => PlayerSubtitleSettings.fromJson({...settings.toJson(), ...changes});

class SubtitleColorEditor extends ConsumerWidget {
  const SubtitleColorEditor({
    super.key,
    required this.target,
    required this.onTarget,
  });

  final SubtitleColorTarget target;
  final ValueChanged<SubtitleColorTarget> onTarget;

  static int _channel(
    PlayerSubtitleSettings settings,
    SubtitleColorTarget target,
    String channel,
  ) => settings.toJson()['${target.name}Color$channel'] as int;

  static Color _color(
    PlayerSubtitleSettings settings,
    SubtitleColorTarget target,
  ) => Color.fromARGB(
    _channel(settings, target, 'A'),
    _channel(settings, target, 'R'),
    _channel(settings, target, 'G'),
    _channel(settings, target, 'B'),
  );

  void _set(WidgetRef ref, Map<String, int> channels, {bool end = true}) {
    final settings = ref.read(subtitleSettingsStateProvider);
    ref
        .read(subtitleSettingsStateProvider.notifier)
        .set(
          changedSubtitleSettings(settings, {
            for (final MapEntry(:key, :value) in channels.entries)
              '${target.name}Color$key': value,
          }),
          end,
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(subtitleSettingsStateProvider);
    final l10n = context.l10n;
    final names = {
      SubtitleColorTarget.text: l10n.text,
      SubtitleColorTarget.border: l10n.border,
      SubtitleColorTarget.background: l10n.background,
    };
    final presets = [
      (const Color(0xFFFFFFFF), l10n.white),
      (const Color(0xFFFFEB3B), l10n.color_yellow),
      (const Color(0xFF00E5FF), l10n.color_cyan),
      (const Color(0xFF69F0AE), l10n.color_green),
      (const Color(0xFFFFAB40), l10n.color_orange),
      (const Color(0xFF000000), l10n.black),
    ];
    final channels = [
      ('R', l10n.color_red, Colors.redAccent),
      ('G', l10n.color_green, Colors.greenAccent),
      ('B', l10n.color_blue, Colors.lightBlueAccent),
      ('A', l10n.color_opacity, Colors.grey.shade400),
    ];
    final edited = _color(settings, target).withValues(alpha: 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ShioriSpace.s16,
            vertical: ShioriSpace.s4,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: context.shiori.color.ink2,
              borderRadius: BorderRadius.circular(ShioriShape.card),
            ),
            padding: const EdgeInsets.all(ShioriSpace.s4),
            child: Builder(
              builder: (context) {
                final tabs = [
                  for (final of in SubtitleColorTarget.values)
                    _ColorTab(
                      label: names[of]!,
                      color: _color(settings, of),
                      selected: target == of,
                      onTap: () => onTarget(of),
                    ),
                ];
                return MediaQuery.textScalerOf(context).scale(10) > 13
                    ? Column(mainAxisSize: MainAxisSize.min, children: tabs)
                    : Table(
                        defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
                        children: [TableRow(children: tabs)],
                      );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ShioriSpace.s16,
            vertical: ShioriSpace.s8,
          ),
          child: Row(
            children: [
              for (final (color, name) in presets)
                Expanded(
                  child: _PresetChip(
                    color: color,
                    current: edited,
                    tooltip: name,
                    onTap: () {
                      final argb = color.toARGB32();
                      _set(ref, {
                        'R': argb >> 16 & 0xff,
                        'G': argb >> 8 & 0xff,
                        'B': argb & 0xff,
                        'A': target == SubtitleColorTarget.background
                            ? 180
                            : 255,
                      });
                    },
                  ),
                ),
            ],
          ),
        ),
        for (final (channel, name, color) in channels)
          SliderTheme(
            data: SliderTheme.of(context)
                .copyWith(activeTrackColor: color, thumbColor: color),
            child: ShioriSliderRow(
              inline: true,
              title: name,
              value: _channel(settings, target, channel).toDouble(),
              min: 0,
              max: 255,
              divisions: 255,
              onChanged: (v) =>
                  _set(ref, {channel: v.round().clamp(0, 255)}, end: false),
              onChangeEnd: (_) => _set(ref, const {}),
            ),
          ),
      ],
    );
  }
}

class _ColorTab extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _ColorTab({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? context.shiori.color.ink3 : Colors.transparent,
      borderRadius: BorderRadius.circular(ShioriShape.cover),
      child: InkWell(
        borderRadius: BorderRadius.circular(ShioriShape.cover),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: ShioriSpace.s8,
            horizontal: ShioriSpace.s4,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: context.shiori.color.fgMuted.withValues(alpha: 0.5),
                    width: 1.5,
                  ),
                ),
              ),
              const SizedBox(width: ShioriSpace.s8),
              Flexible(
                child: Text(
                  label,
                  style: context.shiori.text.meta.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? context.shiori.color.fg
                        : context.shiori.color.fgMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final Color color;

  final Color current;
  final String tooltip;
  final VoidCallback onTap;

  const _PresetChip({
    required this.color,
    required this.current,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final selected = color == current;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          type: MaterialType.transparency,
          child: InkResponse(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              height: tokens.density.minTarget,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? tokens.color.fg : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.35),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 3,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    CircleAvatar(
                      radius: 9,
                      backgroundColor: tokens.color.fg,
                      child: Icon(
                        Symbols.check_rounded,
                        color: tokens.color.ink0,
                        size: 14,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
