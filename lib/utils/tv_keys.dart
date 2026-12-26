import 'package:flutter/services.dart';

bool tvIsSelectKey(LogicalKeyboardKey k) =>
    k == LogicalKeyboardKey.select ||
    k == LogicalKeyboardKey.enter ||
    k == LogicalKeyboardKey.numpadEnter ||
    k == LogicalKeyboardKey.gameButtonA ||
    k == LogicalKeyboardKey.space;

DateTime? _okAt;

void watchTvOk() => HardwareKeyboard.instance.addHandler((event) {
  _okAt = tvIsSelectKey(event.logicalKey) ? DateTime.now() : null;
  return false;
});

bool get tvOkJustPressed =>
    DateTime.now().difference(_okAt ?? DateTime(0)) <
    const Duration(seconds: 2);
