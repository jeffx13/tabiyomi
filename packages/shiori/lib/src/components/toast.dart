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

@immutable
class ShioriToastLine {
  const ShioriToastLine({
    required this.icon,
    this.tone,
    required this.title,
    this.detail,
    this.runs = false,
    this.value,
    required this.action,
    this.other,
    this.onClose,
    this.closeLabel,
  });

  final IconData icon;

  final ShioriToastTone? tone;
  final String title;
  final String? detail;

  final bool runs;
  final double? value;
  final ShioriToastAction action;

  final ShioriToastAction? other;

  final VoidCallback? onClose;
  final String? closeLabel;
}

class ShioriStandingToast extends StatelessWidget {
  const ShioriStandingToast({super.key, required this.lines});

  final List<ShioriToastLine> lines;

  static const _inset = ShioriSpace.s16 + ShioriSpace.s4;

  @override
  Widget build(BuildContext context) {
    final c = context.shiori.color;
    return _Surface(
      child: AnimatedSize(
        duration: ShioriMotion.of(context, ShioriMotion.standard),
        curve: ShioriMotion.standardCurve,
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, line) in lines.indexed)
              Stack(
                children: [
                  if (line.onClose case final close?)
                    Dismissible(
                      key: ValueKey(line.title),
                      onDismissed: (_) => close(),
                      child: _Line(line),
                    )
                  else
                    _Line(line),
                  if (line.runs || i < lines.length - 1)
                    PositionedDirectional(
                      start: _inset,
                      end: _inset,
                      bottom: i < lines.length - 1 ? 0 : 2,
                      child: line.runs
                          ? ShioriProgressBar(value: line.value, height: 2)
                          : Divider(height: 1, thickness: 1, color: c.ink3),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.line);

  final ShioriToastLine line;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final words = Row(
      spacing: ShioriSpace.s12,
      children: [
        Icon(
          line.icon,
          size: tokens.scaled(20),
          color: line.tone == null ? c.fg : _look(context, line.tone!).$2,
        ),
        Expanded(
          child: Wrap(
            spacing: ShioriSpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(line.title, style: _title(tokens)),
              if (line.detail case final detail?)
                Text(
                  detail,
                  style: tokens.text.meta.copyWith(
                    color: c.fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    final close = line.onClose;
    return Semantics(
      liveRegion: !line.runs,
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          ShioriStandingToast._inset,
          ShioriSpace.s4,
          line.onClose == null ? ShioriSpace.s8 : ShioriSpace.s4,
          ShioriSpace.s4,
        ),
        child: _WithButton(
          words: words,
          label: [line.other?.label, line.action.label].nonNulls.join('  '),
          besides:
              (close == null ? 0 : tokens.density.minTarget) +
              (line.other == null ? 0 : 2 * _pillInset),
          button: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (line.other case final other?) _ToastButton(other),
              _ToastPill(line.action),
              // No tooltip, messages are above the overlay that would show it
              if (close != null)
                IconButton(
                  icon: Icon(
                    Symbols.close_rounded,
                    size: tokens.scaled(20),
                    color: c.fgMuted,
                    semanticLabel: line.closeLabel,
                  ),
                  onPressed: close,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WithButton extends StatelessWidget {
  const _WithButton({
    required this.words,
    required this.button,
    required this.label,
    this.besides = 0,
  });

  final Widget words;
  final Widget button;
  final String label;

  final double besides;

  static const _least = 128.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      final pill = TextPainter.computeWidth(
        text: TextSpan(
          text: label,
          style: DefaultTextStyle.of(context).style
              .merge(_buttonText(context.shiori)),
        ),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      );
      final left =
          box.maxWidth - besides - pill - 2 * _pillInset - ShioriSpace.s12;
      return left >= scaler.scale(_least)
          ? Row(
              children: [
                Expanded(child: words),
                const SizedBox(width: ShioriSpace.s12),
                button,
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: ShioriSpace.s8),
                  child: words,
                ),
                button,
              ],
            );
    },
  );
}

const _pillInset = ShioriSpace.s16;

TextStyle _buttonText(ShioriTokens tokens) =>
    tokens.text.meta.copyWith(fontWeight: FontWeight.w700);

TextStyle _title(ShioriTokens tokens) => tokens.text.row.copyWith(
  color: tokens.color.fg,
  fontWeight: FontWeight.w600,
);

(IconData, Color) _look(BuildContext context, ShioriToastTone tone) {
  final c = context.shiori.color;
  return switch (tone) {
    ShioriToastTone.info => (Symbols.info_rounded, c.accentInk),
    ShioriToastTone.success => (
      Symbols.check_circle_rounded,
      c.completed.foreground,
    ),
    ShioriToastTone.warning => (Symbols.warning_rounded, c.offline.foreground),
    ShioriToastTone.error => (Symbols.error_rounded, c.error.foreground),
  };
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

class _ToastPill extends StatelessWidget {
  const _ToastPill(this.action);

  final ShioriToastAction action;

  @override
  Widget build(BuildContext context) => _ToastButton(
    action,
    style: TextButton.styleFrom(
      backgroundColor: context.shiori.color.ink3,
      padding: const EdgeInsets.symmetric(horizontal: _pillInset),
      minimumSize: const Size(0, 40),
      shape: const StadiumBorder(),
    ),
  );
}

class _ToastButton extends StatelessWidget {
  const _ToastButton(this.action, {this.style});

  final ShioriToastAction action;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final plain = TextButton.styleFrom(
      foregroundColor: tokens.color.fg,
      padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s8),
      minimumSize: Size(0, tokens.density.minTarget),
      textStyle: _buttonText(tokens),
    );
    return Semantics(
      container: true,
      button: true,
      label: action.semanticLabel,
      onTap: action.onPressed,
      excludeSemantics: action.semanticLabel != null,
      child: TextButton(
        onPressed: action.onPressed,
        style: style?.merge(plain) ?? plain,
        child: Text(action.label),
      ),
    );
  }
}

class ShioriToastCard extends StatelessWidget {
  const ShioriToastCard({
    super.key,
    required this.message,
    this.detail,
    this.tone = ShioriToastTone.info,
    this.actions = const [],
    this.maxLines = 6,
    this.showIcon = true,
    this.takesFocus = false,
  });

  final String message;

  final String? detail;
  final ShioriToastTone tone;

  final List<ShioriToastAction> actions;
  final int maxLines;

  final bool showIcon;

  final bool takesFocus;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final (icon, tint) = _look(context, tone);

    final Widget words;
    if (actions.length == 1) {
      final iconSize = tokens.scaled(20);
      words = Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          ShioriSpace.s16 + ShioriSpace.s4,
          ShioriSpace.s8,
          ShioriSpace.s8,
          ShioriSpace.s8,
        ),
        child: _WithButton(
          words: Row(
            spacing: ShioriSpace.s12,
            children: [
              if (showIcon) Icon(icon, size: iconSize, color: tint),
              Expanded(child: _words(tokens, _title(tokens))),
            ],
          ),
          label: actions.single.label,
          besides: showIcon ? iconSize + ShioriSpace.s12 : 0,
          button: _focused(_ToastPill(actions.single)),
        ),
      );
    } else {
      words = Padding(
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
                    child: _words(
                      tokens,
                      tokens.text.row.copyWith(color: c.fg, height: 1.35),
                    ),
                  ),
                  if (actions.isNotEmpty)
                    _focused(
                      Wrap(
                        spacing: ShioriSpace.s8,
                        children: [
                          for (final action in actions) _ToastButton(action),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Semantics(
      liveRegion: true,
      container: true,
      child: _Surface(child: words),
    );
  }

  Widget _focused(Widget buttons) =>
      takesFocus ? _TakesFocus(child: buttons) : buttons;

  Widget _words(ShioriTokens tokens, TextStyle style) {
    final said = Text(
      message,
      style: style,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
    return detail == null
        ? said
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              said,
              Text(detail!, style: tokens.caption),
            ],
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
