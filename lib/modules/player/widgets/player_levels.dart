import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/modules/player/widgets/indicator_builder.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/screen_brightness.dart';
import 'package:mangayomi/services/volume_keys.dart';
import 'package:material_ui/material_ui.dart';
import 'package:volume_controller/volume_controller.dart';

class PlayerLevels {
  /// Settings can't be read any more when the controls close
  PlayerLevels({
    required this.rememberVolume,
    required this.rememberBrightness,
  });

  final bool rememberVolume;
  final bool rememberBrightness;

  static bool _brightnessHeld = false;

  static void releaseHandedOver() {
    if (!_brightnessHeld) return;
    _brightnessHeld = false;
    unawaited(ScreenBrightness.reset());
  }

  final ValueNotifier<double> volume = ValueNotifier(0.0);
  final ValueNotifier<bool> volumeShown = ValueNotifier(false);
  Timer? _volumeTimer;
  final ValueNotifier<double> brightness = ValueNotifier(0.0);
  final ValueNotifier<bool> brightnessShown = ValueNotifier(false);
  Timer? _brightnessTimer;

  late final VolumeController _volume;
  bool _disposed = false;

  bool _dragsVolume = false;

  void start({bool again = false}) {
    _volume = VolumeController.instance;

    Future.microtask(() async {
      try {
        _volume.showSystemUI = false;
        final remembered = rememberVolume && !again
            ? settingsRepository.current.playerVolume
            : null;
        if (remembered != null) {
          await _volume.setVolume(remembered.clamp(0.0, 1.0));
          if (!_disposed) _leaveVolumeToThePhone();
        }
      } catch (_) {}
    });

    Future.microtask(() async {
      final remembered = rememberBrightness
          ? settingsRepository.current.playerBrightness
          : null;
      if (remembered != null) {
        _brightnessHeld = true;
        // Set before the await, or closing saves the wrong brightness
        brightness.value = remembered.clamp(0.0, 1.0);
        await ScreenBrightness.set(brightness.value);
      }
      await _readBrightness();
    });
  }

  Future<void> _readBrightness() async {
    final current = await ScreenBrightness.current();
    if (!_disposed && current != null) brightness.value = current;
  }

  Future<void> _readVolume() async {
    try {
      final current = await _volume.getVolume();
      if (!_disposed) volume.value = current;
    } catch (_) {}
  }

  void dragDown({required bool onVolume}) {
    _dragsVolume = onVolume;
    unawaited(_dragsVolume ? _readVolume() : _readBrightness());
  }

  void drag(double down) {
    if (_dragsVolume) {
      _setVolume((volume.value - down).clamp(0, 1));
    } else {
      _setBrightness((brightness.value - down).clamp(0, 1));
    }
  }

  void _remember() {
    if (rememberVolume) {
      _volume
          .getVolume()
          .then((v) => settingsRepository.update((s) => s.playerVolume = v))
          .ignore();
    }
    if (_brightnessHeld && rememberBrightness) {
      final value = brightness.value;
      settingsRepository.update((s) => s.playerBrightness = value);
    }
  }

  /// Wait after setting volume, or iOS shows its volume bar
  void _leaveVolumeToThePhone() {
    _volumeTimer = Timer(
      const Duration(milliseconds: 300),
      VolumeKeys.showVolume,
    );
  }

  void _setVolume(double value) {
    try {
      _volume.setVolume(value);
    } catch (_) {}
    volume.value = value;
    volumeShown.value = true;
    _volumeTimer?.cancel();
    _volumeTimer = Timer(const Duration(milliseconds: 200), () {
      if (!_disposed) {
        volumeShown.value = false;
        _remember();
        _leaveVolumeToThePhone();
      }
    });
  }

  void _setBrightness(double value) {
    _brightnessHeld = true;
    brightness.value = value;
    unawaited(ScreenBrightness.set(value));
    brightnessShown.value = true;
    _brightnessTimer?.cancel();
    _brightnessTimer = Timer(const Duration(milliseconds: 200), () {
      if (!_disposed) {
        brightnessShown.value = false;
        _remember();
      }
    });
  }

  void lifecycleChanged(AppLifecycleState state) {
    if (!_brightnessHeld) return;
    if (state == AppLifecycleState.paused) {
      unawaited(ScreenBrightness.reset());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(ScreenBrightness.set(brightness.value));
    }
  }

  void dispose() {
    _disposed = true;
    _volumeTimer?.cancel();
    unawaited(VolumeKeys.showVolume());
    _brightnessTimer?.cancel();
    _remember();
    volume.dispose();
    volumeShown.dispose();
    brightness.dispose();
    brightnessShown.dispose();

    if (_brightnessHeld && !ReaderChapterNavigation.isNavigatingToChapter) {
      _brightnessHeld = false;
      unawaited(ScreenBrightness.reset());
    }
  }
}

class PlayerLevelIndicator extends StatelessWidget {
  const PlayerLevelIndicator({
    super.key,
    required this.shown,
    required this.value,
    required this.isVolume,
    required this.fade,
  });

  final ValueListenable<bool> shown;
  final ValueNotifier<double> value;
  final bool isVolume;
  final Duration fade;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ValueListenableBuilder(
      valueListenable: shown,
      builder: (context, shown, child) => AnimatedOpacity(
        curve: Curves.easeInOut,
        opacity: shown ? 1.0 : 0.0,
        duration: fade,
        child: MediaIndicatorBuilder(
          value: value,
          isVolumeIndicator: isVolume,
          adaptiveMobilePlacement: true,
          showAtZero: true,
        ),
      ),
    ),
  );
}
