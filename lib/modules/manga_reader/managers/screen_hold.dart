import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/desktop_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/manga_reader/managers/panel_reading.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_position.dart';
import 'package:mangayomi/modules/manga_reader/words/page_words.dart';
import 'package:mangayomi/modules/reader_common/utils/reader_orientation.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_lock.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/services/volume_keys.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/system_ui.dart';

void releaseReaderScreen() {
  readerLock.release();
  VolumeKeys.disable(VolumeKeys.reading);
  releaseReaderOrientation();
  applyReaderScreenBrightness(-1);
  ReaderPosition.pickedWhileAuto = null;
  PageWords.translating = false;
  PanelReading.on = false;
  KeepAwake.release(KeepAwake.reading);
  if (isDesktop) {
    DesktopWindow.app.isFullScreen = false;
  } else {
    restoreSystemUI();
  }
}

class ReaderScreenHold {
  ReaderScreenHold(
    this.ref, {
    required this.onVolumeKey,
    required this.barsShown,
  });

  final WidgetRef ref;

  final void Function({required bool forward}) onVolumeKey;

  final bool Function() barsShown;

  bool _covered = false;
  bool _disposed = false;

  void take() {
    takeVolumeKeys();
    VolumeKeys.heard.addListener(takeVolumeKeys);
    applyReaderOrientation(ref.read(readerOrientationStateProvider));
    applyReaderScreenBrightness(ref.read(readerScreenBrightnessStateProvider));
  }

  void keepAwake() {
    if (ref.read(keepScreenOnReaderStateProvider)) {
      KeepAwake.hold(KeepAwake.reading);
    }
  }

  void watchSettings() {
    ref.listen<bool>(volumeKeysPagingStateProvider, (_, on) {
      _setVolumeKeys(on);
    });
    ref.listen<bool>(keepScreenOnReaderStateProvider, (_, on) {
      on
          ? KeepAwake.hold(KeepAwake.reading)
          : KeepAwake.release(KeepAwake.reading);
    });
    ref.listen<bool>(
      fullScreenReaderStateProvider,
      (_, on) => applyFullScreen(on),
    );
    ref.listen<int>(readerOrientationStateProvider, (_, value) {
      applyReaderOrientation(value);
    });
    ref.listen<int>(readerScreenBrightnessStateProvider, (_, value) {
      applyReaderScreenBrightness(value);
    });
  }

  void lifecycleChanged(AppLifecycleState state) {
    // Volume changes in Control Center or a call must not turn pages
    if (state == AppLifecycleState.inactive) {
      VolumeKeys.disable(VolumeKeys.reading);
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (ref.read(keepScreenOnReaderStateProvider)) {
        KeepAwake.release(KeepAwake.reading);
      }
      VolumeKeys.disable(VolumeKeys.reading);
      applyReaderScreenBrightness(-1);
    } else if (state == AppLifecycleState.resumed) {
      keepAwake();
      takeVolumeKeys();
      applyReaderScreenBrightness(
        ref.read(readerScreenBrightnessStateProvider),
      );
    }
  }

  Future<void> openOver(Future<Object?> Function() push) async {
    _covered = true;
    unawaited(VolumeKeys.disable(VolumeKeys.reading));
    await push();
    _covered = false;
    if (!_disposed) takeVolumeKeys();
  }

  void takeVolumeKeys() =>
      _setVolumeKeys(ref.read(volumeKeysPagingStateProvider));

  void _setVolumeKeys(bool on) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!on ||
        _covered ||
        VolumeKeys.heard.value ||
        lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      VolumeKeys.disable(VolumeKeys.reading);
      return;
    }
    VolumeKeys.enable(VolumeKeys.reading, (up) {
      if (_disposed) return;
      final inverted = ref.read(volumeKeysInvertedStateProvider);
      onVolumeKey(forward: inverted ? up : !up);
    });
  }

  /// Ask the window, desktop can leave full screen without the reader
  void toggleFullScreen() {
    final setting = fullScreenReaderStateProvider;
    final on = isDesktop ? !DesktopWindow.app.isFullScreen : !ref.read(setting);
    if (ref.read(setting) == on) applyFullScreen(on);
    ref.read(setting.notifier).set(on);
  }

  void applyFullScreen(bool on) {
    if (isDesktop) {
      DesktopWindow.app.isFullScreen = on;
    } else if (on && !barsShown()) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    } else {
      restoreSystemUI();
    }
  }

  void barsChanged() {
    if (!isDesktop && ref.read(fullScreenReaderStateProvider)) {
      applyFullScreen(true);
    }
  }

  void dispose() {
    _disposed = true;
    VolumeKeys.heard.removeListener(takeVolumeKeys);
  }
}
