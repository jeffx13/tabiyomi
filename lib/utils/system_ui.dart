import 'package:flutter/services.dart';
import 'package:mangayomi/utils/platform_utils.dart';

/// Wayland fullscreen can freeze, flutter#196529, drop when #196945 ships
final bool mayEnterFullScreenOnItsOwn = !isLinuxWayland;

void restoreSystemUI() => SystemChrome.setEnabledSystemUIMode(
  SystemUiMode.manual,
  overlays: SystemUiOverlay.values,
);

void setPlayerSystemUI({required bool sound}) => sound
    ? restoreSystemUI()
    : SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
