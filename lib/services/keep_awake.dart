import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

abstract final class KeepAwake {
  static const reading = 'reading';

  static const downloading = 'downloading';

  static const serving = 'serving';

  static final _owners = <Object>{};
  static final _expiring = <Object, Timer>{};

  @visibleForTesting
  static Future<void> Function(bool on) apply = (on) async {
    try {
      await (on ? WakelockPlus.enable() : WakelockPlus.disable());
    } catch (error) {
      AppLogger.log('keep awake: $error', logLevel: LogLevel.warning);
    }
  };

  static bool get isHeld => _owners.isNotEmpty;

  /// Set every time, the video player package may turn it off
  static void hold(Object owner) {
    _owners.add(owner);
    apply(true);
  }

  static void holdFor(Object owner, Duration time) {
    _expiring[owner]?.cancel();
    hold(owner);
    _expiring[owner] = Timer(time, () => release(owner));
  }

  static void release(Object owner) {
    _expiring.remove(owner)?.cancel();
    if (_owners.remove(owner) && _owners.isEmpty) apply(false);
  }
}
