import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

bool tvIsSelectKey(LogicalKeyboardKey k) =>
    k == LogicalKeyboardKey.select ||
    k == LogicalKeyboardKey.enter ||
    k == LogicalKeyboardKey.numpadEnter ||
    k == LogicalKeyboardKey.gameButtonA ||
    k == LogicalKeyboardKey.space;

class TvOk {
  bool _pressed = false, _held = false;

  KeyEventResult onKey(
    KeyEvent event, {
    required VoidCallback onTap,
    VoidCallback? onHold,
  }) {
    if (!tvIsSelectKey(event.logicalKey)) return KeyEventResult.ignored;
    switch (event) {
      case KeyDownEvent():
        _pressed = true;
        _held = false;
      case KeyRepeatEvent():
        _held = _pressed;
      case KeyUpEvent():
        if (!_pressed) return KeyEventResult.ignored;
        _pressed = false;
        _held && onHold != null ? onHold() : onTap();
    }
    return KeyEventResult.handled;
  }
}

DateTime? _okAt;

void watchTvOk() => HardwareKeyboard.instance.addHandler((event) {
  _okAt = tvIsSelectKey(event.logicalKey) ? DateTime.now() : null;
  return false;
});

bool get tvOkJustPressed =>
    DateTime.now().difference(_okAt ?? DateTime(0)) <
    const Duration(seconds: 2);
