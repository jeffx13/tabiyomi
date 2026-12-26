import 'package:flutter/services.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:window_manager/window_manager.dart';

/// Wayland fullscreen can freeze, flutter#196529, drop when #196945 ships
final bool mayEnterFullScreenOnItsOwn = !isLinuxWayland;

void restoreSystemUI() => SystemChrome.setEnabledSystemUIMode(
  SystemUiMode.manual,
  overlays: SystemUiOverlay.values,
);

void setPlayerSystemUI({required bool sound}) => sound
    ? restoreSystemUI()
    : SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);

Future<bool> setFullScreen({bool? value}) async {
  if (value != null) {
    await windowManager.setFullScreen(value);
    return value;
  }
  final isFullScreen = await windowManager.isFullScreen();
  await windowManager.setFullScreen(!isFullScreen);
  return !isFullScreen;
}
