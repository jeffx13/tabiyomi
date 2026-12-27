import 'dart:ffi';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:media_kit/media_kit.dart';

/// On swipe-away Android ends Flutter before mpv, mpv must not call back
class AppMpv extends NativePlayer {
  AppMpv({required super.configuration}) {
    if (isAndroid) _taken = AppLifecycleListener(onDetach: _hush);
  }

  AppLifecycleListener? _taken;

  void _hush() {
    if (ctx != nullptr) mpv.mpv_set_wakeup_callback(ctx, nullptr, nullptr);
  }

  @override
  Future<void> dispose({bool synchronized = true}) async {
    await super.dispose(synchronized: synchronized);
    _taken?.dispose();
  }
}
