import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class ScreenBrightness {
  ScreenBrightness._();

  static const _channel = MethodChannel(
    'com.kodjodevf.mangayomi.screen_brightness',
  );

  @visibleForTesting
  static bool? debugSupported;

  static bool get isSupported =>
      debugSupported ?? (Platform.isAndroid || Platform.isIOS) && !isTv;

  static Future<void> set(double value) =>
      _call('set', value.clamp(0.01, 1.0).toDouble());

  static Future<double?> current() async {
    if (!isSupported) return null;
    try {
      final value = await _channel.invokeMethod<double>('get');
      return value?.clamp(0.0, 1.0).toDouble();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<bool> reducesTransparency() async {
    if (!Platform.isIOS) return false;
    try {
      return await _channel.invokeMethod<bool>('reducesTransparency') ?? false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> reset() => _call('reset');

  static Future<void> _call(String method, [Object? argument]) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod(method, argument);
    } on MissingPluginException catch (_) {
    } on PlatformException catch (_) {}
  }
}
