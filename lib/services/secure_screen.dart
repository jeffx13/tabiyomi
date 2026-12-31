import 'dart:io';

import 'package:flutter/services.dart';
import 'package:mangayomi/utils/error_toast.dart';

enum SecureScreenMode { never, incognito, always }

bool isScreenSecure(SecureScreenMode mode, {required bool incognito}) =>
    switch (mode) {
      SecureScreenMode.never => false,
      SecureScreenMode.incognito => incognito,
      SecureScreenMode.always => true,
    };

abstract final class SecureScreen {
  static const _channel = MethodChannel(
    'com.kodjodevf.mangayomi.secure_screen',
  );

  static bool _secure = false;

  static Future<void> apply(bool secure) async {
    if (!Platform.isAndroid || secure == _secure) return;
    _secure = secure;
    try {
      await _channel.invokeMethod('set', secure);
    } catch (e, s) {
      recordError(e, stack: s, source: 'secure_screen');
    }
  }
}
