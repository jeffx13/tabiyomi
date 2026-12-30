import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

class DesktopWindow {
  @visibleForTesting
  DesktopWindow();

  static DesktopWindow app = DesktopWindow();

  /// Cached, the current window changes while a sign-in page has focus
  Window? get _window =>
      isMobile ? null : _found ??= WindowManager.instance.getCurrent();
  Window? _found;

  bool get isFullScreen => _window?.isFullScreen ?? false;
  set isFullScreen(bool value) => _window?.isFullScreen = value;

  bool toggleFullScreen() => isFullScreen = !isFullScreen;

  bool get isAlwaysOnTop => _window?.isAlwaysOnTop ?? false;
  set isAlwaysOnTop(bool value) => _window?.isAlwaysOnTop = value;

  bool get isMinimized => _window?.isMinimized ?? false;
  bool get isMaximized => _window?.isMaximized ?? false;
  void maximize() => _window?.maximize();

  Rect? get bounds => _window?.bounds.toRect();
  set size(Size value) => _window?.setSize(value.toNative(), false);
  set position(Offset value) => _window?.position = value.toNative();

  List<Rect> get displays => [
    for (final display in DisplayManager.instance.getAll())
      display.workArea.toRect(),
  ];

  VoidCallback listen({
    required VoidCallback onChanged,
    required Future<void> Function() onClose,
  }) {
    final window = _window;
    if (window == null) return () {};
    final id = window.addListener((event) async {
      switch (event) {
        case WindowMovedEvent() ||
            WindowResizedEvent() ||
            WindowMaximizedEvent() ||
            WindowRestoredEvent():
          onChanged();
        case WindowCloseRequestedEvent():
          await onClose();
        default:
      }
    });
    return () => window.removeListener(id);
  }
}
