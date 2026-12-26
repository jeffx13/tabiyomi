import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:window_manager/window_manager.dart' show windowManager;

mixin AlwaysOnTopStateMixin<T extends StatefulWidget> on State<T> {
  bool? _savedAlwaysOnTop;

  bool _alwaysOnTop = false;

  bool get supportsAlwaysOnTop => !kIsWeb && isDesktop;

  @override
  void initState() {
    super.initState();
    _initAlwaysOnTop();
  }

  @override
  void dispose() {
    super.dispose();
    unpinWindow();
  }

  void toggleAlwaysOnTop() {
    setState(() => _alwaysOnTop = !_alwaysOnTop);
    windowManager.setAlwaysOnTop(_alwaysOnTop);
  }

  Future<void> _initAlwaysOnTop() async {
    if (supportsAlwaysOnTop) {
      _savedAlwaysOnTop = await windowManager.isAlwaysOnTop();
      if (mounted) {
        setState(() => _alwaysOnTop = _savedAlwaysOnTop!);
      }
    }
  }

  void unpinWindow() {
    final saved = _savedAlwaysOnTop;
    if (saved == null) return;
    _alwaysOnTop = saved;
    windowManager.setAlwaysOnTop(saved);
  }
}
