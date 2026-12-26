import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/utils/tv_keys.dart';

class TvPill extends StatefulWidget {
  const TvPill({
    super.key,
    required this.label,
    required this.onTap,
    this.onLongPress,
    this.onMenu,
    this.icon,
    this.focusNode,
    this.selected = false,
    this.autofocus = false,
  });
  final String label;
  final IconData? icon;
  final FocusNode? focusNode;
  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  final VoidCallback? onMenu;

  @override
  State<TvPill> createState() => _TvPillState();
}

class _TvPillState extends State<TvPill> {
  bool _focused = false;
  bool _held = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final accent = context.shiori.color.accentInk;
    final bg = _focused
        ? accent
        : widget.selected
        ? context.shiori.color.chosen
        : context.shiori.color.fgMuted.withValues(alpha: 0.14);
    final fg = _focused ? ShioriColors.onFill(accent) : context.shiori.color.fg;
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => _focused = f);
        if (f && context.mounted && Scrollable.maybeOf(context) != null) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: ShioriMotion.standard,
            curve: Curves.easeOut,
          );
        }
      },
      onKeyEvent: (node, event) {
        final onMenu = widget.onMenu;
        if (onMenu != null &&
            event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.contextMenu) {
          onMenu();
          return KeyEventResult.handled;
        }
        if (!tvIsSelectKey(event.logicalKey)) return KeyEventResult.ignored;
        if (event is KeyDownEvent) {
          _held = false;
          _pressed = true;
          return KeyEventResult.handled;
        }
        if (event is KeyRepeatEvent) {
          if (_pressed) _held = true;
          return KeyEventResult.handled;
        }
        if (event is KeyUpEvent) {
          if (!_pressed) return KeyEventResult.ignored;
          final longPress = widget.onLongPress;
          if (_held && longPress != null) {
            longPress();
          } else {
            widget.onTap();
          }
          _held = false;
          _pressed = false;
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedContainer(
          duration: ShioriMotion.fast,
          curve: Curves.easeOut,
          transform: Matrix4.identity()
            ..scaleByDouble(
              _focused ? 1.08 : 1.0,
              _focused ? 1.08 : 1.0,
              _focused ? 1.08 : 1.0,
              1,
            ),
          transformAlignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ShioriShape.card),
            color: bg,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(
                  widget.icon,
                  size: 14,
                  color: widget.selected && !_focused ? accent : fg,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  color: fg,
                  fontWeight: widget.selected
                      ? FontWeight.w700
                      : FontWeight.w600,
                  fontSize: ShioriType.reference.meta.fontSize,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
