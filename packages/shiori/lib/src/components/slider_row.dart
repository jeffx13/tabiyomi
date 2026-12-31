import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../alphas.dart';
import '../tokens.dart';
import 'setting_changes.dart';

SliderInteraction get shioriSliderInteraction =>
    switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.iOS => SliderInteraction.slideThumb,
      _ => SliderInteraction.tapAndSlide,
    };

class ShioriSliderRow extends StatelessWidget {
  const ShioriSliderRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.onChanged,
    this.onChangeEnd,
    this.valueLabel,
    this.defaultValue,
    this.onReset,
    this.resetTooltip,
    this.stepTooltips,
    this.saveOnEnd = false,
    this.inline = false,
  });

  final String title;

  final String? subtitle;
  final IconData? icon;
  final double value;
  final double min;
  final double max;
  final int? divisions;

  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  final bool saveOnEnd;

  final bool inline;

  final String Function(double value)? valueLabel;
  final double? defaultValue;
  final VoidCallback? onReset;

  final String? resetTooltip;

  final (String decrease, String increase)? stepTooltips;

  @override
  Widget build(BuildContext context) {
    if (saveOnEnd) {
      return _SaveOnEndSlider(
        value: value,
        builder: (shown, live, end) => ShioriSliderRow(
          title: title,
          subtitle: subtitle,
          icon: icon,
          value: shown,
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged == null ? null : live,
          onChangeEnd: (v) {
            end(v);
            onChanged?.call(v);
            onChangeEnd?.call(v);
          },
          valueLabel: valueLabel,
          defaultValue: defaultValue,
          onReset: onReset,
          resetTooltip: resetTooltip,
          stepTooltips: stepTooltips,
          inline: inline,
        ),
      );
    }
    final tokens = context.shiori;
    final c = tokens.color;
    final enabled = onChanged != null;
    final tell = ShioriSettingChanges.of(context);
    void end(double v) {
      tell?.call(title);
      onChangeEnd?.call(v);
    }

    String plain(double v) =>
        v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
    final label = valueLabel?.call(value) ?? plain(value);
    String spoken(double v) {
      final text = valueLabel?.call(v) ?? '';
      return text.isEmpty ? plain(v) : text;
    }

    final showReset =
        onReset != null && defaultValue != null && value != defaultValue;
    final fg = enabled ? c.fg : c.fg.withValues(alpha: Alphas.disabled);
    final slider = _DpadSlider(
      enabled: enabled && tokens.density == ShioriDensity.tv,
      step: _step,
      value: value,
      min: min,
      max: max,
      onChanged: (v) {
        onChanged?.call(v);
        end(v);
      },
      child: ShioriSliderSemantics(
        label: title,
        value: value,
        min: min,
        max: max,
        step: _step,
        format: spoken,
        onChanged: onChanged == null
            ? null
            : (v) {
                onChanged?.call(v);
                end(v);
              },
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            tickMarkShape: SliderTickMarkShape.noTickMark,
            trackShape: min < 0 && max > 0
                ? _FromZeroTrack(-min / (max - min))
                : null,
            padding: inline
                ? const EdgeInsets.symmetric(vertical: ShioriSpace.s12)
                : null,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: label.isEmpty ? null : label,
            onChanged: onChanged,
            onChangeEnd: end,
            allowedInteraction: shioriSliderInteraction,
          ),
        ),
      ),
    );
    if (inline) return _line(context, slider, label, fg, end);
    return Padding(
      padding: const EdgeInsets.only(top: ShioriSpace.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension,
            ),
            padding: EdgeInsetsDirectional.only(
              start: ShioriSpace.s16,
              end: ShioriSpace.s16 - (showReset ? _besideIcon : 0),
            ),
            child: Row(
              spacing: ShioriSpace.s16,
              children: [
                if (icon != null)
                  Icon(icon, color: c.fgMuted, size: tokens.scaled(24)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      ExcludeSemantics(
                        child: Text(
                          title,
                          style: tokens.text.body.copyWith(
                            color: fg,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: tokens.text.meta.copyWith(color: c.fgMuted),
                        ),
                    ],
                  ),
                ),
                if (label.isNotEmpty)
                  ExcludeSemantics(
                    child: Text(
                      label,
                      style: tokens.text.row.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                if (showReset)
                  IconButton(
                    tooltip: resetTooltip,
                    color: c.fgMuted,
                    onPressed: enabled
                        ? () {
                            tell?.call(title);
                            onReset!();
                          }
                        : null,
                    icon: const Icon(Symbols.restart_alt_rounded),
                  ),
              ],
            ),
          ),
          _withSteps(context, slider, end),
        ],
      ),
    );
  }

  Widget _line(
    BuildContext context,
    Widget slider,
    String label,
    Color fg,
    ValueChanged<double> end,
  ) {
    final tokens = context.shiori;
    final scaler = MediaQuery.textScalerOf(context);
    Widget step(int direction, IconData icon, String tooltip) => IconButton(
      tooltip: tooltip,
      visualDensity: const VisualDensity(horizontal: -1),
      padding: EdgeInsets.zero,
      iconSize: tokens.scaled(20),
      onPressed: onChanged == null ? null : () => _stepBy(direction, end),
      icon: Icon(icon),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: tokens.density.minTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              SizedBox(
                width: math.min(box.maxWidth * .3, scaler.scale(88)),
                child: ExcludeSemantics(
                  child: _whole(title, tokens.text.row.copyWith(color: fg)),
                ),
              ),
              const SizedBox(width: ShioriSpace.s12),
              if (stepTooltips case (final decrease, _))
                step(-1, Symbols.remove_rounded, decrease),
              Expanded(child: slider),
              if (stepTooltips case (_, final increase))
                step(1, Symbols.add_rounded, increase),
              const SizedBox(width: ShioriSpace.s8),
              SizedBox(
                width: math.min(box.maxWidth * .2, scaler.scale(48)),
                child: ExcludeSemantics(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      label,
                      style: tokens.text.row.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _whole(String text, TextStyle style) => LayoutBuilder(
    builder: (context, box) {
      final words = TextPainter(
        text: TextSpan(
          text: text.replaceAll(' ', '\n'),
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final longest = words.width.ceilToDouble();
      words.dispose();
      final shown = Text(text, style: style);
      return longest <= box.maxWidth
          ? shown
          : FittedBox(
              alignment: AlignmentDirectional.centerStart,
              fit: BoxFit.scaleDown,
              child: SizedBox(width: longest, child: shown),
            );
    },
  );

  double get _step => (max - min) / (divisions ?? 20);

  static const _besideThumb = 14.0, _besideIcon = 12.0;

  void _stepBy(int direction, ValueChanged<double> end) {
    final next = (value + direction * _step).clamp(min, max);
    if (next == value) return;
    onChanged?.call(next);
    end(next);
  }

  Widget _withSteps(
    BuildContext context,
    Widget slider,
    ValueChanged<double> end,
  ) {
    final tooltips = stepTooltips;
    if (tooltips == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ShioriSpace.s16 - _besideThumb,
        ),
        child: slider,
      );
    }
    final enabled = onChanged != null;
    final color = context.shiori.color.fgMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s16 - _besideIcon,
      ),
      child: Row(
        children: [
          IconButton(
            color: color,
            tooltip: tooltips.$1,
            onPressed: enabled && value > min ? () => _stepBy(-1, end) : null,
            icon: const Icon(Symbols.remove_rounded),
          ),
          Expanded(child: slider),
          IconButton(
            color: color,
            tooltip: tooltips.$2,
            onPressed: enabled && value < max ? () => _stepBy(1, end) : null,
            icon: const Icon(Symbols.add_rounded),
          ),
        ],
      ),
    );
  }
}

class ShioriSliderSemantics extends StatelessWidget {
  const ShioriSliderSemantics({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.format,
    required this.onChanged,
    required this.child,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final double step;
  final String Function(double value) format;

  final ValueChanged<double>? onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final set = onChanged;
    double to(double v) => v.clamp(min, max);
    return Semantics(
      container: true,
      slider: true,
      enabled: set != null,
      label: label,
      value: format(to(value)),
      increasedValue: format(to(value + step)),
      decreasedValue: format(to(value - step)),
      onIncrease: set == null ? null : () => set(to(value + step)),
      onDecrease: set == null ? null : () => set(to(value - step)),
      child: ExcludeSemantics(child: child),
    );
  }
}

/// A Slider takes all four arrows and traps a TV remote
class _DpadSlider extends StatefulWidget {
  const _DpadSlider({
    required this.enabled,
    required this.step,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.child,
  });

  final bool enabled;
  final double step;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final Widget child;

  @override
  State<_DpadSlider> createState() => _DpadSliderState();
}

class _DpadSliderState extends State<_DpadSlider> {
  bool _focused = false;

  /// Held keys repeat faster than frames, step from the last sent value
  double? _sent;

  @override
  void didUpdateWidget(_DpadSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sent = null;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (direction == 0) return KeyEventResult.ignored;
    final current = _sent ?? widget.value;
    final next = (current + direction * widget.step).clamp(
      widget.min,
      widget.max,
    );
    if (next != current) widget.onChanged(_sent = next);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final accent = context.shiori.color.accent;
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: _onKey,
      child: AnimatedContainer(
        duration: ShioriMotion.fast,
        decoration: BoxDecoration(
          color: _focused
              ? accent.withValues(alpha: Alphas.focus)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(ShioriShape.card),
          border: Border.all(
            color: _focused ? accent : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: ExcludeFocus(child: widget.child),
      ),
    );
  }
}

class _SaveOnEndSlider extends StatefulWidget {
  const _SaveOnEndSlider({required this.value, required this.builder});

  final double value;
  final Widget Function(
    double shown,
    ValueChanged<double> live,
    ValueChanged<double> end,
  )
  builder;

  @override
  State<_SaveOnEndSlider> createState() => _SaveOnEndSliderState();
}

class _SaveOnEndSliderState extends State<_SaveOnEndSlider> {
  double? _dragging;

  @override
  Widget build(BuildContext context) => widget.builder(
    _dragging ?? widget.value,
    (v) => setState(() => _dragging = v),
    (_) => setState(() => _dragging = null),
  );
}

class _FromZeroTrack extends RoundedRectSliderTrackShape {
  const _FromZeroTrack(this.zero);

  final double zero;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final share = textDirection == TextDirection.ltr ? zero : 1 - zero;
    final from = track.left + track.width * share;
    void draw(Rect rect, Color? on, Color? off) => context.canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(track.height / 2)),
      Paint()..color = Color.lerp(off, on, enableAnimation.value)!,
    );
    draw(
      track,
      sliderTheme.inactiveTrackColor,
      sliderTheme.disabledInactiveTrackColor,
    );
    draw(
      Rect.fromLTRB(
        math.min(from, thumbCenter.dx),
        track.top,
        math.max(from, thumbCenter.dx),
        track.bottom,
      ),
      sliderTheme.activeTrackColor,
      sliderTheme.disabledActiveTrackColor,
    );
  }
}
