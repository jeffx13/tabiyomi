import 'package:material_ui/material_ui.dart';

import '../alphas.dart';
import '../tokens.dart';

class ShioriOverlayPill extends StatefulWidget {
  const ShioriOverlayPill({
    super.key,
    required this.onTap,
    this.onLongPress,
    this.icon,
    this.label,
    this.tooltip,
    this.emphasized = false,
    this.compact = false,
    this.trailingIcon,
    this.semanticsValue,
  }) : assert(icon != null || label != null, 'An icon or a label is needed.');

  final VoidCallback onTap;
  final GestureLongPressCallback? onLongPress;
  final IconData? icon;
  final String? label;

  final String? tooltip;
  final bool emphasized;

  final bool compact;

  final IconData? trailingIcon;

  final String? semanticsValue;

  @override
  State<ShioriOverlayPill> createState() => _ShioriOverlayPillState();
}

class _ShioriOverlayPillState extends State<ShioriOverlayPill> {
  bool _focused = false;
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final baseColor = widget.emphasized ? c.accent : ShioriScrim.underText;
    final foreground = widget.emphasized ? c.onAccent : Colors.white;
    final background = (_pressed || _hovered)
        ? Color.alphaBlend(
            foreground.withValues(alpha: Alphas.focus),
            baseColor,
          )
        : baseColor;
    final iconSize = tokens.scaled(widget.compact ? 16 : 18);
    final pill = AnimatedContainer(
      duration: ShioriMotion.of(context, ShioriMotion.fast),
      padding: EdgeInsets.symmetric(
        horizontal: widget.compact ? ShioriSpace.s8 : ShioriSpace.s12,
        vertical: widget.compact ? ShioriSpace.s4 : ShioriSpace.s4 + 2,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(ShioriShape.pill),
        border: Border.all(
          color: _focused ? c.accent : Colors.transparent,
          width: 2,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: ShioriSpace.s4,
        children: [
          if (widget.icon != null)
            Icon(widget.icon, size: iconSize, color: foreground),
          if (widget.label != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: tokens.scaled(160)),
              child: Text(
                widget.label!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tokens.text.meta.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          if (widget.trailingIcon != null)
            Icon(widget.trailingIcon, size: iconSize, color: foreground),
        ],
      ),
    );
    final target = MergeSemantics(
      child: Semantics(
        button: true,
        label: widget.tooltip ?? widget.label,
        value:
            widget.semanticsValue ??
            (widget.tooltip != null ? widget.label : null),
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onFocusChange: (f) => setState(() => _focused = f),
          onHighlightChanged: (v) => setState(() => _pressed = v),
          onHover: (v) => setState(() => _hovered = v),
          customBorder: const StadiumBorder(),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
          focusColor: Colors.transparent,
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: tokens.density.minTarget,
                minHeight: tokens.density.minTarget,
              ),
              child: Center(widthFactor: 1, heightFactor: 1, child: pill),
            ),
          ),
        ),
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: widget.tooltip == null
          ? target
          : Tooltip(
              message: widget.tooltip!,
              excludeFromSemantics: true,
              child: target,
            ),
    );
  }
}

class ShioriOverlayIconButton extends StatefulWidget {
  const ShioriOverlayIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.emphasized = false,
    this.size = 28,
    this.focusNode,
  });

  final Widget icon;
  final String tooltip;

  final VoidCallback? onPressed;
  final bool emphasized;

  final double size;
  final FocusNode? focusNode;

  @override
  State<ShioriOverlayIconButton> createState() =>
      _ShioriOverlayIconButtonState();
}

class _ShioriOverlayIconButtonState extends State<ShioriOverlayIconButton> {
  bool _focused = false;
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final enabled = widget.onPressed != null;
    final glyph = tokens.scaled(widget.size);
    final strength = enabled ? 1.0 : Alphas.disabled;
    final foreground =
        (widget.emphasized && enabled ? c.onAccent : Colors.white).withValues(
          alpha: strength,
        );
    final extent = widget.emphasized
        ? glyph * 2
        : glyph < tokens.density.minTarget
        ? tokens.density.minTarget
        : glyph + ShioriSpace.s16;
    final baseColor = !widget.emphasized
        ? Colors.transparent
        : enabled
        ? c.accent
        : Colors.white.withValues(alpha: Alphas.tint);
    final buttonColor = enabled && (_pressed || _hovered)
        ? (widget.emphasized
              ? Color.alphaBlend(
                  foreground.withValues(alpha: Alphas.focus),
                  baseColor,
                )
              : Colors.white.withValues(alpha: Alphas.tint))
        : baseColor;
    final button = AnimatedContainer(
      duration: ShioriMotion.of(context, ShioriMotion.fast),
      width: extent,
      height: extent,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: buttonColor,
        border: Border.all(
          color: _focused ? c.accent : Colors.transparent,
          width: 2.5,
        ),
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: foreground, size: glyph),
        child: widget.icon,
      ),
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.tooltip,
        child: Tooltip(
          message: widget.tooltip,
          excludeFromSemantics: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              focusNode: widget.focusNode,
              onTap: widget.onPressed,
              onFocusChange: (f) => setState(() => _focused = f),
              onHighlightChanged: (v) => setState(() => _pressed = v),
              onHover: (v) => setState(() => _hovered = v),
              customBorder: const CircleBorder(),
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              splashFactory: NoSplash.splashFactory,
              focusColor: Colors.transparent,
              child: ExcludeSemantics(child: button),
            ),
          ),
        ),
      ),
    );
  }
}

class ShioriOverlayPanel extends StatelessWidget {
  const ShioriOverlayPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(
      ShioriSpace.s12,
      ShioriSpace.s8,
      ShioriSpace.s12,
      ShioriSpace.s4,
    ),
    this.maxWidth = 960,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: ShioriScrim.panel,
            borderRadius: BorderRadius.circular(ShioriShape.sheet),
          ),
          child: IconTheme.merge(
            data: const IconThemeData(color: Colors.white),
            child: DefaultTextStyle.merge(
              style: tokens.text.meta.copyWith(color: Colors.white),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class ShioriGestureGauge extends StatelessWidget {
  const ShioriGestureGauge({
    super.key,
    required this.value,
    required this.icon,
    required this.label,
    this.height = 160,
  });

  final double value;
  final IconData icon;

  final String label;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final level = value.clamp(0.0, 1.0);
    final width = tokens.scaled(40);
    return Semantics(
      label: label,
      value: '${(level * 100).round()}%',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ShioriScrim.panel,
          borderRadius: BorderRadius.circular(ShioriShape.pill),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: ShioriSpace.s8,
            children: [
              SizedBox(
                width: width,
                child: Text(
                  '${(level * 100).round()}',
                  textAlign: TextAlign.center,
                  style: tokens.text.badge.copyWith(
                    color: Colors.white,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Container(
                width: ShioriSpace.s8,
                height: tokens.scaled(height),
                alignment: Alignment.bottomCenter,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: Alphas.hairline),
                  borderRadius: BorderRadius.circular(ShioriShape.pill),
                ),
                child: FractionallySizedBox(
                  heightFactor: level,
                  widthFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.color.accent,
                      borderRadius: BorderRadius.circular(ShioriShape.pill),
                    ),
                  ),
                ),
              ),
              Icon(icon, size: tokens.scaled(20), color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}
