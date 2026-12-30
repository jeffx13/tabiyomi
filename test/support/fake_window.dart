import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/desktop_window.dart';

class FakeWindow implements DesktopWindow {
  FakeWindow.install() {
    final before = DesktopWindow.app;
    DesktopWindow.app = this;
    addTearDown(() => DesktopWindow.app = before);
  }

  final asked = <String>[];

  bool _fullScreen = false;
  @override
  bool get isFullScreen => _fullScreen;
  @override
  set isFullScreen(bool value) {
    asked.add('full screen $value');
    _fullScreen = value;
  }

  @override
  bool toggleFullScreen() => isFullScreen = !isFullScreen;

  @override
  bool isAlwaysOnTop = false;
  @override
  bool isMinimized = false;
  @override
  bool isMaximized = false;
  @override
  void maximize() => asked.add('maximize');

  int measured = 0;

  Rect _bounds = const Rect.fromLTWH(40, 60, 1000, 700);
  @override
  Rect? get bounds {
    measured++;
    return _bounds;
  }

  set bounds(Rect? value) => _bounds = value!;
  @override
  set size(Size value) => asked.add('size ${value.width} ${value.height}');
  @override
  set position(Offset value) => asked.add('position ${value.dx} ${value.dy}');

  @override
  List<Rect> displays = const [Rect.fromLTWH(0, 0, 1920, 1080)];

  @override
  VoidCallback listen({
    required VoidCallback onChanged,
    required Future<void> Function() onClose,
  }) => () {};
}
