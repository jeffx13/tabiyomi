import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/book_reader/book_keeper.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';
import 'package:mangayomi/modules/reader_common/utils/reader_orientation.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_lock.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/services/volume_keys.dart';
import 'package:mangayomi/utils/desktop_window.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/system_ui.dart';

class BookPhone {
  BookPhone(
    this.context,
    this.ref, {
    required this.turnPage,
    required this.keeper,
  });

  final BuildContext context;
  final WidgetRef ref;

  final void Function({required bool forward}) turnPage;

  final BookKeeper keeper;

  bool covered = false;

  void take() {
    if (ref.read(keepScreenOnReaderStateProvider)) {
      KeepAwake.hold(KeepAwake.reading);
    }
    if (!isDesktop && ref.read(fullScreenReaderStateProvider)) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    }
  }

  void arrive() {
    VolumeKeys.heard.addListener(volumeKeys);
    volumeKeys();
    applyReaderOrientation(ref.read(readerOrientationStateProvider));
    applyReaderScreenBrightness(ref.read(readerScreenBrightnessStateProvider));
  }

  void follow() {
    ref.listen(
      readerOrientationStateProvider,
      (_, v) => applyReaderOrientation(v),
    );
    ref.listen(
      readerScreenBrightnessStateProvider,
      (_, v) => applyReaderScreenBrightness(v),
    );
    ref.listen(fullScreenReaderStateProvider, (_, on) {
      if (isDesktop) return;
      on
          ? SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive)
          : restoreSystemUI();
    });
  }

  void away() {
    if (ref.read(keepScreenOnReaderStateProvider)) {
      KeepAwake.release(KeepAwake.reading);
    }
    applyReaderScreenBrightness(-1);
  }

  void back() {
    if (ref.read(keepScreenOnReaderStateProvider)) {
      KeepAwake.hold(KeepAwake.reading);
    }
    if (covered) return;
    applyReaderScreenBrightness(ref.read(readerScreenBrightnessStateProvider));
  }

  Future<void> coveredBy(Future<Object?> push) async {
    covered = true;
    keeper.pause();
    volumeKeys();
    applyReaderScreenBrightness(-1);
    final fullScreen = !isDesktop && ref.read(fullScreenReaderStateProvider);
    if (fullScreen) restoreSystemUI();
    await push;
    if (!context.mounted) return;
    covered = false;
    take();
    keeper.resume();
    volumeKeys();
    applyReaderScreenBrightness(ref.read(readerScreenBrightnessStateProvider));
  }

  void volumeKeys() {
    final voice = NovelTtsService.instance;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (voice.state == TtsState.playing ||
        voice.waiting ||
        VolumeKeys.heard.value ||
        covered ||
        lifecycle != null && lifecycle != AppLifecycleState.resumed ||
        !ref.read(volumeKeysPagingStateProvider)) {
      VolumeKeys.disable(VolumeKeys.reading);
      return;
    }
    VolumeKeys.enable(VolumeKeys.reading, (up) {
      if (!context.mounted) return;
      final inverted = ref.read(volumeKeysInvertedStateProvider);
      turnPage(forward: inverted ? up : !up);
    });
  }

  void giveBack({required bool switching}) {
    VolumeKeys.heard.removeListener(volumeKeys);
    if (switching) return;
    readerLock.release();
    VolumeKeys.disable(VolumeKeys.reading);
    releaseReaderOrientation();
    applyReaderScreenBrightness(-1);
    if (isDesktop) {
      DesktopWindow.app.isFullScreen = false;
    } else {
      restoreSystemUI();
    }
    KeepAwake.release(KeepAwake.reading);
  }
}
