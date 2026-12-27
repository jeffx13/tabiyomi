import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../tokens.dart';
import 'glass.dart';
import 'loading.dart';

enum ShioriToastTone { info, success, warning, error }

@immutable
class ShioriToastAction {
  const ShioriToastAction(this.label, this.onPressed, {this.semanticLabel});

  final String label;
  final VoidCallback onPressed;

  final String? semanticLabel;
}

/// A FadeTransition around it would hide the page from the glass blur
class ShioriToastFade extends StatelessWidget {
  const ShioriToastFade({super.key, required this.shown, required this.child});

  final Animation<double> shown;
  final Widget child;

  static double _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Shown>()?.much ?? 1;

  @override
  Widget build(BuildContext context) {
    final around = _of(context);
    return AnimatedBuilder(
      animation: shown,
      builder: (_, child) => _Shown(much: around * shown.value, child: child!),
      child: child,
    );
  }
}

class _Shown extends InheritedWidget {
  const _Shown({required this.much, required super.child});

  final double much;

  @override
  bool updateShouldNotify(_Shown oldWidget) => oldWidget.much != much;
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

  static const _inset = ShioriSpace.s24;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    return _Surface(
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: _inset,
              end: ShioriSpace.s12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: ShioriSpace.s8,
                    ),
                    child: Wrap(
                      spacing: ShioriSpace.s8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: tokens.text.row.copyWith(color: c.fg),
                        ),
                        Text(
                          message,
                          style: tokens.text.meta.copyWith(
                            color: c.fg,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _ToastButton(stop),
              ],
            ),
          ),
          PositionedDirectional(
            start: _inset,
            end: _inset,
            bottom: 2,
            child: ShioriProgressBar(value: value, height: 2),
          ),
        ],
      ),
    );
  }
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
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final words = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ShioriSpace.s12,
      children: [
        Icon(icon, size: tokens.scaled(20), color: c.fg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: tokens.text.row.copyWith(color: c.fg)),
              if (message case final message?)
                Text(message, style: tokens.text.meta.copyWith(color: c.fg)),
            ],
          ),
        ),
      ],
    );
    final buttons = [
      _ToastButton(action),
      IconButton(
        icon: Icon(
          Symbols.close_rounded,
          size: tokens.scaled(20),
          color: c.fgMuted,
          semanticLabel: closeLabel,
        ),
        onPressed: onClose,
      ),
    ];
    return Semantics(
      liveRegion: true,
      container: true,
      explicitChildNodes: true,
      child: _Surface(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            ShioriSpace.s16,
            ShioriSpace.s12,
            ShioriSpace.s8,
            ShioriSpace.s12,
          ),
          child: MediaQuery.textScalerOf(context).scale(1) > 1.3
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
      ),
    );
  }
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 480),
    child: ShioriGlass(
      radius: ShioriSpace.s24,
      opacity: ShioriToastFade._of(context),
      overWebView: true,
      child: Material(type: MaterialType.transparency, child: child),
    ),
  );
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
