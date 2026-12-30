import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mangayomi/utils/platform_utils.dart';

/// iOS has no volume key events, so watch the volume and keep it at half
class VolumeKeys {
  VolumeKeys._();

  static const _channel = MethodChannel('com.kodjodevf.mangayomi.volume_keys');

  static const reading = 'reading';
  static const casting = 'casting';

  static final _owners = <String, void Function(bool up)>{};

  static final heard = ValueNotifier(false);
  static final _sounding = <Object>{};

  static void sounds(Object who, {required bool on}) {
    on ? _sounding.add(who) : _sounding.remove(who);
    heard.value = _sounding.isNotEmpty;
  }

  @visibleForTesting
  static bool? debugSupported;

  static bool get isSupported =>
      debugSupported ?? (Platform.isAndroid || Platform.isIOS);

  static Future<void> enable(String who, void Function(bool up) onPress) async {
    if (!isSupported) return;
    _owners
      ..remove(who)
      ..[who] = onPress;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'press') {
        _owners.values.lastOrNull?.call(call.arguments == 'up');
      }
    });
    try {
      await _channel.invokeMethod('enable');
    } on MissingPluginException {
      _owners.remove(who);
    } on PlatformException {
      _owners.remove(who);
    }
  }

  // iOS hides its volume HUD while the volume view is in the window
  static Future<void> showVolume() async {
    if (!isIOS) return;
    try {
      await _channel.invokeMethod('showVolume');
    } on MissingPluginException catch (_) {}
  }

  static Future<void> disable(String who) async {
    if (_owners.remove(who) == null || _owners.isNotEmpty) return;
    try {
      await _channel.invokeMethod('disable');
    } on MissingPluginException catch (_) {
    } on PlatformException catch (_) {}
  }
}
