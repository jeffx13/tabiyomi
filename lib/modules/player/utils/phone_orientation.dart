import 'package:flutter/services.dart';

abstract final class PhoneOrientation {
  static const _channel = MethodChannel(
    'com.kodjodevf.mangayomi.device_orientation',
  );
  static Object? _owner;

  static DeviceOrientation? side;

  static bool _sideways(Object? held) {
    final now = switch (held) {
      'landscapeLeft' => DeviceOrientation.landscapeLeft,
      'landscapeRight' => DeviceOrientation.landscapeRight,
      _ => null,
    };
    side = now ?? side;
    return now != null;
  }

  static void listen(Object owner, void Function(bool sideways) onHeld) {
    _owner = owner;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'held') onHeld(_sideways(call.arguments));
    });
    _channel.invokeMethod<void>('start').ignore();
  }

  static Future<bool> get sideways async =>
      _sideways(await _channel.invokeMethod<String>('held'));

  static bool cancel(Object owner) {
    if (_owner != owner) return false;
    _owner = null;
    _channel.setMethodCallHandler(null);
    _channel.invokeMethod<void>('stop').ignore();
    return true;
  }
}
