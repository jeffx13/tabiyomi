import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/utils/desktop_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/player/providers/anime_player_controller_provider.dart';
import 'package:mangayomi/modules/player/utils/phone_orientation.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/rotation_lock.dart';
import 'package:mangayomi/utils/system_ui.dart';

void releaseHandedOverOrientation() =>
    RotationLock.setOrientations(AnimePlayerOrientationMixin._anyOrientation);

bool _firstPlayer = true;

void forgetPlayerFullscreen() => _firstPlayer = true;

mixin AnimePlayerOrientationMixin<T extends riv.ConsumerStatefulWidget>
    on riv.ConsumerState<T> {
  ValueNotifier<bool> get orientationLocked;

  static const _anyOrientation = [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];

  DeviceOrientation? _sideAsked;

  static bool? _heldSideways;
  DateTime _turnedAt = DateTime(0);

  DateTime? _leftByTurn;

  bool _free = false;

  Timer? _settling;

  bool? _sidewaysWhenLocked;

  static bool _holdingPortrait = false;

  bool _sound = false;

  bool get screenIsLandscape {
    final size =
        WidgetsBinding.instance.platformDispatcher.implicitView?.physicalSize;
    return size != null && size.width > size.height;
  }

  bool get onIpad {
    if (!isIOS) return false;
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (view == null) return false;
    return view.physicalSize.shortestSide / view.devicePixelRatio >= 600;
  }

  bool get _openLandscape =>
      ref.read(forceLandscapePlayerStateProvider) ||
      ref.read(fullScreenPlayerStateProvider) ||
      (screenIsLandscape && !onIpad);

  void startScreen({
    required bool continuing,
    required ValueChanged<bool> onFullscreen,
    bool sound = false,
  }) {
    if (!isDesktop) {
      _sound = sound;
      // iOS's portrait lock can't undo a landscape-only request
      final landscape =
          !sound &&
          (continuing
              ? ref.read(forceLandscapePlayerStateProvider) ||
                    ref.read(fullscreenProvider)
              : _openLandscape);
      startOrientation(landscape);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(fullscreenProvider.notifier).state = landscape;
      });
    } else if (_firstPlayer) {
      final global =
          !sound &&
          ref.read(fullScreenPlayerStateProvider) &&
          mayEnterFullScreenOnItsOwn;
      // The window isn't ready until after the first frame
      WidgetsBinding.instance.addPostFrameCallback((_) {
        DesktopWindow.app.isFullScreen = global;
        ref.read(fullscreenProvider.notifier).state = global;
        onFullscreen(global);
      });
      _firstPlayer = false;
    } else {
      onFullscreen(ref.read(fullscreenProvider));
    }
  }

  void turnScreenFor({required bool sound}) {
    if (isDesktop) return;
    _sound = sound;
    final landscape = !sound && _openLandscape;
    if (onIpad) {
      ref.read(fullscreenProvider.notifier).state = landscape;
      return;
    }
    _holdingPortrait = false;
    _setFullscreenOnPhone(landscape);
  }

  void switchFullscreen(bool isFullscreen, ValueChanged<bool> onFullscreen) {
    final on = !isFullscreen;
    if (isDesktop) {
      DesktopWindow.app.isFullScreen = on;
      ref.read(fullscreenProvider.notifier).state = on;
    } else {
      toggleFullscreenOnPhone(isFullscreen);
    }
    onFullscreen(on);
  }

  void startOrientation(bool landscape) {
    if (onIpad) return;
    _setOrientation(landscape);
    if (isIOS) {
      PhoneOrientation.listen(this, _onPhoneHeld);
      RotationLock.addListener(_onScreenTurned);
    }
    orientationLocked.addListener(_pinOrientationWhileLocked);
    if (orientationLocked.value) {
      _pinOrientationWhileLocked();
    } else if (landscape) {
      _freeOnceSideways();
    }
  }

  void stopOrientation() {
    if (onIpad) return;
    _settling?.cancel();
    final last = PhoneOrientation.cancel(this);
    RotationLock.removeListener(_onScreenTurned);
    orientationLocked.removeListener(_pinOrientationWhileLocked);
    if (ReaderChapterNavigation.isNavigatingToChapter) return;
    if (isIOS && screenIsLandscape && _heldSideways != true) {
      RotationLock.standUp();
    } else {
      RotationLock.setOrientations(_anyOrientation);
    }
    if (!last) return;
    _holdingPortrait = false;
    _heldSideways = null;
  }

  void toggleFullscreenOnPhone(bool isFullscreen) {
    _log(isFullscreen ? 'pill: leave fullscreen' : 'pill: fullscreen');
    if (onIpad) {
      ref.read(fullscreenProvider.notifier).state = !isFullscreen;
      return;
    }
    if (!isFullscreen && _lockShows) RotationLock.sawOn();
    _holdingPortrait = isFullscreen && isIOS;
    _setFullscreenOnPhone(!isFullscreen);
  }

  bool get _lockShows {
    final now = DateTime.now();
    if (_heldSideways == true) {
      return !_holdingPortrait &&
          !screenIsLandscape &&
          now.difference(_turnedAt) > const Duration(seconds: 1);
    }
    final left = _leftByTurn;
    return left != null && now.difference(left) < const Duration(seconds: 20);
  }

  void _setOrientation(bool landscape) {
    if (landscape && !_free) {
      RotationLock.setLandscape(_sideAsked = PhoneOrientation.side);
      return;
    }
    RotationLock.setOrientations(
      _holdingPortrait ? const [DeviceOrientation.portraitUp] : _anyOrientation,
    );
  }

  void _setFullscreenOnPhone(bool fullscreen, {bool free = false}) {
    _settling?.cancel();
    _free = free;
    ref.read(fullscreenProvider.notifier).state = fullscreen;
    _setOrientation(fullscreen);
    if (fullscreen) _freeOnceSideways();
  }

  void _freeOnceSideways() {
    if (_free) return;
    _settling?.cancel();
    _settling = Timer(const Duration(seconds: 1), () {
      if (_holdsStill || RotationLock.on) return;
      if (_heldSideways != true || !ref.read(fullscreenProvider)) return;
      _free = true;
      _setOrientation(true);
    });
  }

  bool get _holdsStill =>
      !mounted ||
      _sound ||
      orientationLocked.value ||
      ref.read(forceLandscapePlayerStateProvider);

  void _onScreenTurned(bool landscape) {
    if (_holdsStill) return;
    if (!landscape) {
      _onUprightInFullscreen();
    } else if (!ref.read(fullscreenProvider)) {
      _log('screen turned sideways by itself: fullscreen');
      _holdingPortrait = false;
      _setFullscreenOnPhone(true, free: true);
    }
  }

  void _onUprightInFullscreen() {
    if (!_free || screenIsLandscape || !ref.read(fullscreenProvider)) return;
    _settling?.cancel();
    _settling = Timer(const Duration(milliseconds: 500), () async {
      final sideways = await PhoneOrientation.sideways;
      if (_holdsStill || _away || !_free || screenIsLandscape) return;
      if (!ref.read(fullscreenProvider)) return;
      if (sideways) {
        RotationLock.sawOn();
        _free = false;
        _setOrientation(true);
      } else {
        _leaveByTurn();
      }
    });
  }

  void _onPhoneHeld(bool sideways) {
    if (_away) return;
    final was = _heldSideways;
    if (was != sideways) {
      _heldSideways = sideways;
      _turnedAt = DateTime.now();
      _leftByTurn = null;
    }
    // iOS won't flip to the other landscape side unless asked for that side
    if (sideways &&
        PhoneOrientation.side != _sideAsked &&
        !_free &&
        !_sound &&
        !orientationLocked.value &&
        ref.read(fullscreenProvider)) {
      _setOrientation(true);
    }
    if (_holdsStill) return;
    final fullscreen = ref.read(fullscreenProvider);
    if (was == sideways) {
      _onUprightInFullscreen();
    } else if (_holdingPortrait) {
      _holdingPortrait = false;
      _setOrientation(fullscreen);
    } else if (fullscreen && sideways) {
      _freeOnceSideways();
    } else if (fullscreen && was == true) {
      _leaveByTurn();
    }
  }

  void _leaveByTurn() {
    if (RotationLock.on) {
      _log('turned upright, lock on: stay in fullscreen');
      return;
    }
    _log('turned upright: leave fullscreen');
    _leftByTurn = DateTime.now();
    _setFullscreenOnPhone(false);
  }

  bool get _away => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => true,
    _ => false,
  };

  void _pinOrientationWhileLocked() {
    if (!mounted) return;
    if (orientationLocked.value) {
      _settling?.cancel();
      _sidewaysWhenLocked = _heldSideways;
      if (screenIsLandscape) {
        RotationLock.pinLandscape(PhoneOrientation.side);
      } else {
        RotationLock.setOrientations(const [DeviceOrientation.portraitUp]);
      }
      return;
    }
    final fullscreen = ref.read(fullscreenProvider);
    if (!ref.read(forceLandscapePlayerStateProvider) &&
        fullscreen &&
        _heldSideways == false &&
        _sidewaysWhenLocked == true &&
        !RotationLock.on) {
      _leaveByTurn();
    } else {
      _setOrientation(fullscreen);
      if (fullscreen) _freeOnceSideways();
    }
  }

  void _log(String message) => AppLogger.log('[player] $message');
}
