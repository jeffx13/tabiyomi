import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/utils/tv_keys.dart';

class TvRowFocusScope extends InheritedNotifier<ValueNotifier<Object?>> {
  const TvRowFocusScope({
    super.key,
    required ValueNotifier<Object?> super.notifier,
    required super.child,
  });

  static Object? activeRow(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<TvRowFocusScope>()
      ?.notifier
      ?.value;

  static ValueNotifier<Object?>? notifierOf(BuildContext context) =>
      (context
                  .getElementForInheritedWidgetOfExactType<TvRowFocusScope>()
                  ?.widget
              as TvRowFocusScope?)
          ?.notifier;
}

class TvListRow extends StatefulWidget {
  const TvListRow({super.key, required this.children});
  final List<Widget> children;

  @override
  State<TvListRow> createState() => _TvListRowState();
}

class _TvListRowState extends State<TvListRow> {
  final Object _id = Object();
  ValueNotifier<Object?>? _scope;
  bool _focused = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = TvRowFocusScope.notifierOf(context);
  }

  @override
  void dispose() {
    // Clearing now would notify listeners during teardown
    final scope = _scope;
    if (scope != null && scope.value == _id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scope.value == _id) scope.value = null;
      });
    }
    super.dispose();
  }

  void _onFocusChange(bool hasFocus) {
    if (hasFocus != _focused) setState(() => _focused = hasFocus);
    final scope = _scope;
    if (scope == null) return;
    if (hasFocus) {
      scope.value = _id;
    } else if (scope.value == _id) {
      scope.value = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.shiori.color.accentInk;
    final active = TvRowFocusScope.activeRow(context);
    final fadedBack = active != null && active != _id;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _onFocusChange,
      child: AnimatedOpacity(
        duration: ShioriMotion.fast,
        curve: Curves.easeOut,
        opacity: fadedBack ? 0.7 : 1.0,
        child: AnimatedContainer(
          duration: ShioriMotion.fast,
          curve: Curves.easeOut,
          margin: const EdgeInsets.symmetric(vertical: 3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ShioriShape.card),
            color: _focused
                ? Color.lerp(
                    accent,
                    Colors.white,
                    0.35,
                  )!.withValues(alpha: 0.16)
                : Colors.transparent,
          ),
          child: Row(children: widget.children),
        ),
      ),
    );
  }
}

class TvRowButton extends StatefulWidget {
  const TvRowButton({
    super.key,
    required this.onTap,
    required this.child,
    this.focusNode,
    this.autofocus = false,
    this.onLongPress,
  });
  final VoidCallback onTap;
  final Widget child;
  final FocusNode? focusNode;

  /// A held OK repeats, so with this set a tap fires on release
  final VoidCallback? onLongPress;

  final bool autofocus;

  @override
  State<TvRowButton> createState() => _TvRowButtonState();
}

class _TvRowButtonState extends State<TvRowButton> {
  bool _focused = false;
  bool _held = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final accent = context.shiori.color.accentInk;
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
        if (!tvIsSelectKey(event.logicalKey)) return KeyEventResult.ignored;
        final longPress = widget.onLongPress;
        if (longPress == null) {
          if (event is KeyDownEvent) {
            widget.onTap();
          }
          return KeyEventResult.handled;
        }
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
          if (_held) {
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
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ShioriShape.card),
            color: _focused
                ? accent.withValues(alpha: 0.32)
                : Colors.transparent,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
