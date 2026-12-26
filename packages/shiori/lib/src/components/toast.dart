import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../tokens.dart';
import 'loading.dart';

enum ShioriToastTone { info, success, warning, error }

@immutable
class ShioriToastAction {
  const ShioriToastAction(this.label, this.onPressed, {this.semanticLabel});

  final String label;
  final VoidCallback onPressed;

  final String? semanticLabel;
}

class ShioriProgressToast extends StatelessWidget {
  const ShioriProgressToast({
    super.key,
    required this.title,
    required this.message,
    required this.value,
    required this.stop,
  });

  final String title;
  final String message;

  final double? value;
  final ShioriToastAction stop;

  @override
  Widget build(BuildContext context) => _Standing(
    title: title,
    message: message,
    below: Padding(
      padding: const EdgeInsets.only(top: ShioriSpace.s8),
      child: ShioriProgressBar(
        value: value,
        height: ShioriSpace.s4,
        raised: true,
      ),
    ),
    buttons: [_ToastButton(stop)],
  );
}

class ShioriAskToast extends StatelessWidget {
  const ShioriAskToast({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    required this.action,
    required this.onClose,
    required this.closeLabel,
  });

  final IconData icon;
  final String title;
  final String? message;
  final ShioriToastAction action;
  final VoidCallback onClose;
  final String closeLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    explicitChildNodes: true,
    child: _Standing(
      icon: icon,
      title: title,
      message: message,
      buttons: [
        _ToastButton(action),
        IconButton(
          icon: Icon(
            Symbols.close_rounded,
            size: context.shiori.scaled(20),
            color: context.shiori.color.fgMuted,
            semanticLabel: closeLabel,
          ),
          onPressed: onClose,
        ),
      ],
    ),
  );
}

class _Standing extends StatelessWidget {
  const _Standing({
    this.icon,
    required this.title,
    required this.message,
    this.below,
    required this.buttons,
  });

  final IconData? icon;
  final String title;
  final String? message;
  final Widget? below;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final under = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final words = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon case final icon?)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s12),
            child: Icon(icon, size: tokens.scaled(20), color: c.fg),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: tokens.text.row.copyWith(color: c.fg)),
              if (message case final message?)
                Text(
                  message,
                  style: tokens.text.meta.copyWith(
                    color: c.fgMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ?below,
            ],
          ),
        ),
      ],
    );
    return _Surface(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          ShioriSpace.s16,
          ShioriSpace.s12,
          ShioriSpace.s8,
          ShioriSpace.s12,
        ),
        child: under
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  words,
                  Row(mainAxisSize: MainAxisSize.min, children: buttons),
                ],
              )
            : Row(
                spacing: ShioriSpace.s8,
                children: [
                  Expanded(child: words),
                  ...buttons,
                ],
              ),
      ),
    );
  }
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.shiori.color;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Material(
        color: c.ink3,
        elevation: 6,
        shadowColor: ShioriScrim.shadow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ShioriShape.card),
          side: BorderSide(color: c.hairline),
        ),
        child: child,
      ),
    );
  }
}

class _ToastButton extends StatelessWidget {
  const _ToastButton(this.action);

  final ShioriToastAction action;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return Semantics(
      container: true,
      button: true,
      label: action.semanticLabel,
      onTap: action.onPressed,
      excludeSemantics: action.semanticLabel != null,
      child: TextButton(
        onPressed: action.onPressed,
        style: TextButton.styleFrom(
          foregroundColor: tokens.color.fg,
          padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s8),
          minimumSize: Size(0, tokens.density.minTarget),
          textStyle: tokens.text.meta.copyWith(fontWeight: FontWeight.w700),
        ),
        child: Text(action.label),
      ),
    );
  }
}

class ShioriToastCard extends StatelessWidget {
  const ShioriToastCard({
    super.key,
    required this.message,
    this.tone = ShioriToastTone.info,
    this.actions = const [],
    this.maxLines = 6,
    this.showIcon = true,
    this.takesFocus = false,
  });

  final String message;
  final ShioriToastTone tone;

  final List<ShioriToastAction> actions;
  final int maxLines;

  final bool showIcon;

  final bool takesFocus;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final (IconData icon, Color tint) = switch (tone) {
      ShioriToastTone.info => (Symbols.info_rounded, c.accentInk),
      ShioriToastTone.success => (
        Symbols.check_circle_rounded,
        c.completed.foreground,
      ),
      ShioriToastTone.warning => (
        Symbols.warning_rounded,
        c.offline.foreground,
      ),
      ShioriToastTone.error => (Symbols.error_rounded, c.error.foreground),
    };

    final body = tokens.text.row.copyWith(color: c.fg, height: 1.35);
    final buttons = Wrap(
      spacing: ShioriSpace.s8,
      children: [for (final action in actions) _ToastButton(action)],
    );

    return Semantics(
      liveRegion: true,
      container: true,
      child: _Surface(
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: showIcon ? ShioriSpace.s16 : ShioriSpace.s8,
            end: actions.isEmpty ? ShioriSpace.s16 : ShioriSpace.s8,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: ShioriSpace.s4,
            children: [
              if (showIcon)
                Padding(
                  padding: const EdgeInsets.only(top: ShioriSpace.s12 + 1),
                  child: Icon(icon, size: tokens.scaled(20), color: tint),
                ),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: -ShioriSpace.s8,
                  children: [
                    Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        ShioriSpace.s8,
                        ShioriSpace.s12,
                        actions.isEmpty ? 0 : ShioriSpace.s8,
                        ShioriSpace.s12,
                      ),
                      child: Text(
                        message,
                        style: body,
                        maxLines: maxLines,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (actions.isNotEmpty)
                      takesFocus ? _TakesFocus(child: buttons) : buttons,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageScope extends FocusScopeNode {
  _MessageScope() : super(debugLabel: 'message');
}

bool messageHasFocus() =>
    FocusManager.instance.primaryFocus?.nearestScope is _MessageScope;

class _TakesFocus extends StatefulWidget {
  const _TakesFocus({required this.child});
  final Widget child;

  @override
  State<_TakesFocus> createState() => _TakesFocusState();
}

class _TakesFocusState extends State<_TakesFocus> {
  final _buttons = _MessageScope();

  final _before = FocusManager.instance.primaryFocus;
  late final _page = _before?.nearestScope;

  @override
  void initState() {
    super.initState();
    _page;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _buttons.nextFocus();
    });
  }

  @override
  void dispose() {
    if (_buttons.hasFocus) _giveBack();
    _buttons.dispose();
    super.dispose();
  }

  FocusNode? _giveBack() {
    final to = [_before, _page].where((n) => n?.parent != null).firstOrNull;
    return to?..requestFocus();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final way = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
      LogicalKeyboardKey.arrowRight => TraversalDirection.right,
      _ => null,
    };
    if (way == null || event is KeyUpEvent) return KeyEventResult.ignored;
    if (_buttons.focusedChild?.focusInDirection(way) ?? false) {
      return KeyEventResult.handled;
    }
    final to = _giveBack();
    if (to == null) return KeyEventResult.ignored;
    FocusManager.instance.applyFocusChangesIfNeeded();
    FocusManager.instance.primaryFocus?.focusInDirection(way);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) =>
      FocusScope(node: _buttons, onKeyEvent: _onKey, child: widget.child);
}
