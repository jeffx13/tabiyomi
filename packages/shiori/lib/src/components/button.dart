import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../alphas.dart';
import '../tokens.dart';

enum ShioriButtonVariant { primary, secondary, quiet }

class ShioriRoundButton extends StatelessWidget {
  const ShioriRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.onLongPress,
    this.holdLabel,
  });

  static const double around = 2;

  final IconData icon;

  final String label;

  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  final String? holdLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final side = tokens.scaled(40);
    return Tooltip(
      message: [label, ?holdLabel].join('\n'),
      excludeFromSemantics: true,
      triggerMode: onLongPress == null ? null : TooltipTriggerMode.manual,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        label: label,
        onLongPressHint: holdLabel,
        child: IconButton(
          padding: EdgeInsets.zero,
          constraints: BoxConstraints.tight(Size.square(side + 2 * around)),
          style: const ButtonStyle(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: onPressed,
          onLongPress: onLongPress,
          icon: Container(
            width: side,
            height: side,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.color.fg.withValues(alpha: Alphas.tint),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: tokens.scaled(20), color: tokens.color.fg),
          ),
        ),
      ),
    );
  }
}

class ShioriButton extends StatelessWidget {
  const ShioriButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = ShioriButtonVariant.primary,
    this.icon,
    this.iconAtEnd = false,
    this.destructive = false,
    this.expand = false,
    this.autofocus = false,
    this.dense = false,
    this.maxLines = 1,
  }) : onCard = false;

  const ShioriButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.destructive = false,
    this.expand = false,
    this.autofocus = false,
    this.maxLines = 1,
    this.onCard = false,
  }) : variant = ShioriButtonVariant.secondary,
       iconAtEnd = false,
       dense = false;

  const ShioriButton.quiet({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.destructive = false,
    this.expand = false,
    this.autofocus = false,
    this.maxLines = 1,
    this.iconAtEnd = false,
  }) : variant = ShioriButtonVariant.quiet,
       dense = false,
       onCard = false;

  final String label;

  final VoidCallback? onPressed;
  final ShioriButtonVariant variant;

  final IconData? icon;

  final bool iconAtEnd;

  final bool destructive;

  final bool expand;
  final bool autofocus;

  final bool dense;

  final bool onCard;

  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final scheme = Theme.of(context).colorScheme;
    final c = tokens.color;

    final (Color bg, Color fg) = switch (variant) {
      ShioriButtonVariant.primary =>
        destructive ? (scheme.error, scheme.onError) : (c.accent, c.onAccent),
      ShioriButtonVariant.secondary => (
        onCard ? c.ink0 : c.fg.withValues(alpha: Alphas.tint),
        destructive ? c.error.foreground : c.fg,
      ),
      ShioriButtonVariant.quiet => (
        Colors.transparent,
        destructive ? c.error.foreground : c.fg,
      ),
    };

    final style = ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? (variant == ShioriButtonVariant.quiet
                  ? Colors.transparent
                  : c.fg.withValues(alpha: Alphas.tint))
            : bg,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? c.fg.withValues(alpha: Alphas.disabled)
            : fg,
      ),
      overlayColor: WidgetStatePropertyAll(fg.withValues(alpha: Alphas.focus)),
      minimumSize: WidgetStatePropertyAll(
        Size.square(
          dense
              ? math.min(tokens.density.minTarget, 40)
              : tokens.density.minTarget,
        ),
      ),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: ShioriSpace.s16,
          vertical: maxLines > 1 ? ShioriSpace.s8 : 0,
        ),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      textStyle: WidgetStatePropertyAll(
        tokens.text.row.copyWith(fontWeight: FontWeight.w700),
      ),
      elevation: const WidgetStatePropertyAll(0),
      animationDuration: ShioriMotion.fast,
    );

    final text = Text(
      label,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: maxLines > 1 ? TextAlign.center : null,
    );
    final child = icon == null
        ? text
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: ShioriSpace.s8,
            children: [
              if (!iconAtEnd) Icon(icon, size: tokens.scaled(20)),
              Flexible(child: text),
              if (iconAtEnd) Icon(icon, size: tokens.scaled(20)),
            ],
          );

    final button = variant == ShioriButtonVariant.quiet
        ? TextButton(
            onPressed: onPressed,
            autofocus: autofocus,
            style: style,
            child: child,
          )
        : FilledButton(
            onPressed: onPressed,
            autofocus: autofocus,
            style: style,
            child: child,
          );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}
