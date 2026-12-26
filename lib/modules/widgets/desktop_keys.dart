import 'dart:async';

import 'package:flutter/gestures.dart' show HitTestResult, kBackMouseButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

bool isOnScreen(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return false;
  final hit = HitTestResult();
  WidgetsBinding.instance.hitTestInView(
    hit,
    box.localToGlobal(box.size.center(Offset.zero)),
    View.of(context).viewId,
  );
  return hit.path.any((entry) => entry.target == box);
}

class DesktopKeys extends StatelessWidget {
  const DesktopKeys({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  void _back() {
    if (PageKeys._close()) return;
    // router.pop skips PopScope, popRoute asks it
    unawaited(router.routerDelegate.popRoute());
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    // AltGr arrives as Ctrl+Alt and types characters on some layouts
    if (key == LogicalKeyboardKey.keyF &&
        (keys.isControlPressed || keys.isMetaPressed) &&
        !keys.isAltPressed) {
      return PageKeys._find() ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    final escape = key == LogicalKeyboardKey.escape;
    final altLeft = key == LogicalKeyboardKey.arrowLeft && keys.isAltPressed;
    if (!escape && !altLeft) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null) {
      if (ModalRoute.of(focused) is PopupRoute) return KeyEventResult.ignored;
      if (altLeft &&
          focused.findAncestorStateOfType<EditableTextState>() != null) {
        return KeyEventResult.ignored;
      }
    }
    _back();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (event.buttons & kBackMouseButton != 0) _back();
    },
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: child,
    ),
  );
}

class PageKeys extends StatefulWidget {
  const PageKeys({super.key, this.find, this.close, required this.child});

  final VoidCallback? find;

  final bool Function()? close;

  final Widget child;

  static final _pages = <_PageKeysState>[];

  static Iterable<PageKeys> _onScreen() => _pages.reversed
      .where((page) => isOnScreen(page.context))
      .map((page) => page.widget);

  static bool _close() =>
      _onScreen().any((page) => page.close?.call() ?? false);

  static bool _find() {
    for (final page in _onScreen()) {
      if (page.find case final find?) {
        find();
        return true;
      }
    }
    return false;
  }

  @override
  State<PageKeys> createState() => _PageKeysState();
}

class _PageKeysState extends State<PageKeys> {
  @override
  void initState() {
    super.initState();
    PageKeys._pages.add(this);
  }

  @override
  void dispose() {
    PageKeys._pages.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
