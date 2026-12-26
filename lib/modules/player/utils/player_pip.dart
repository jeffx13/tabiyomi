import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:media_kit_video/media_kit_video.dart';

class PlayerPip {
  final ValueNotifier<bool> shown = ValueNotifier(false);
  bool get active => shown.value;

  void enter(VideoController controller, {required bool autoEnter}) {
    final pip = controller.pictureInPicture;
    if (isIOS) {
      unawaited(pip.enter());
      return;
    }
    // enter() does nothing on Android
    final state = controller.player.state;
    unawaited(
      pip.start(
        handle: 0,
        videoSize: Size(
          (state.width ?? 16).toDouble(),
          (state.height ?? 9).toDouble(),
        ),
        autoEnter: autoEnter,
        startImmediately: true,
      ),
    );
  }

  void onEvent(PipEvent event, {required VoidCallback onClosed}) {
    AppLogger.log('[pip] $event');
    switch (event) {
      case PipWillStart() || PipDidStart():
        shown.value = true;
      case PipClosed():
        shown.value = false;
        onClosed();
      case PipDidStop() || PipFailed():
        shown.value = false;
      default:
    }
  }

  void dispose() => shown.dispose();
}
