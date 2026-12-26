import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';

/// No API for the lock, so check whether the screen can turn
abstract final class RotationLock {
  static var _state = RotationLockState();
  static final _listeners = <void Function(bool landscape)>{};
  static _Observer? _observer;

  static bool get on => _state.on(DateTime.now());

  static void start() {
    if (_observer != null || !isIOS) return;
    _state.seen(_screenIsLandscape);
    WidgetsBinding.instance.addObserver(_observer = _Observer());
  }

  @visibleForTesting
  static void reset() {
    if (_observer case final observer?) {
      WidgetsBinding.instance.removeObserver(observer);
    }
    _observer = null;
    _state = RotationLockState();
    _allowed = const [];
    _listeners.clear();
  }

  static void addListener(void Function(bool landscape) onTurned) =>
      _listeners.add(onTurned);

  static void removeListener(void Function(bool landscape) onTurned) =>
      _listeners.remove(onTurned);

  static void sawOn() {
    AppLogger.log('[rotation] the screen stays upright: the lock is on');
    _state.sawOn();
  }

  static int _requests = 0;
  static List<DeviceOrientation> _allowed = const [];

  static Future<void> setOrientations(List<DeviceOrientation> orientations) {
    _requests++;
    _state.asked(orientations, DateTime.now());
    final allowed = _allowed;
    _allowed = orientations;
    // iOS rejects a side not allowed yet and goes back to the last one
    if (isIOS &&
        allowed.isNotEmpty &&
        orientations.isNotEmpty &&
        !orientations.any(allowed.contains)) {
      SystemChrome.setPreferredOrientations(const []).ignore();
    }
    return SystemChrome.setPreferredOrientations(orientations);
  }

  /// iOS stays sideways until the phone moves, so go upright first
  static Future<void> standUp() async {
    final upright = setOrientations(const [DeviceOrientation.portraitUp]);
    final request = _requests;
    await upright;
    await Future<void>.delayed(RotationLockState.forcedTurnWindow);
    if (request == _requests) await setOrientations(const []);
  }

  static const _screen = MethodChannel(
    'com.kodjodevf.mangayomi.device_orientation',
  );

  static Future<void> setLandscape(DeviceOrientation? side) =>
      _landscape(side, 'sensorLandscape');

  static Future<void> pinLandscape(DeviceOrientation? side) =>
      _landscape(side, 'locked');

  static Future<void> _landscape(DeviceOrientation? side, String android) {
    final asked = setOrientations(
      side != null
          ? [side]
          : const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ],
    );
    // Call after Flutter's request, which locks Android to one side
    if (isAndroid) _screen.invokeMethod<void>(android).ignore();
    return asked;
  }

  static bool? get _screenIsLandscape {
    final size =
        WidgetsBinding.instance.platformDispatcher.implicitView?.physicalSize;
    if (size == null || size.isEmpty) return null;
    return size.width > size.height;
  }
}

class _Observer with WidgetsBindingObserver {
  bool _hidden = false;

  @override
  void didChangeMetrics() {
    final landscape = RotationLock._screenIsLandscape;
    if (landscape == null) return;
    if (!RotationLock._state.screenChanged(landscape, DateTime.now())) return;
    AppLogger.log(
      '[rotation] iOS turned the screen to '
      '${landscape ? 'landscape: the lock is off' : 'portrait'}',
    );
    for (final onTurned in [...RotationLock._listeners]) {
      onTurned(landscape);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden) _hidden = true;
    if (state != AppLifecycleState.resumed) return;
    if (!_hidden) RotationLock._state.covered(DateTime.now());
    _hidden = false;
  }
}

@visibleForTesting
class RotationLockState {
  static const forcedTurnWindow = Duration(milliseconds: 1500);

  static const coveredWindow = Duration(seconds: 30);

  bool _on = false;

  bool _free = true;
  bool? _landscape;
  DateTime? _forcedAt, _coveredAt;

  bool on(DateTime now) {
    final coveredAt = _coveredAt;
    return _on &&
        (coveredAt == null || now.difference(coveredAt) >= coveredWindow);
  }

  void seen(bool? landscape) => _landscape = landscape;

  void sawOn() {
    _on = true;
    _coveredAt = null;
  }

  void covered(DateTime now) => _coveredAt = now;

  void asked(List<DeviceOrientation> orientations, DateTime now) {
    bool allows(bool landscape) =>
        orientations.isEmpty ||
        orientations.any((o) => _isLandscape(o) == landscape);
    _free = allows(true) && allows(false);
    final landscape = _landscape;
    if (landscape != null && !allows(landscape)) _forcedAt = now;
  }

  bool screenChanged(bool landscape, DateTime now) {
    final was = _landscape;
    _landscape = landscape;
    if (was == null || was == landscape) return false;
    final forcedAt = _forcedAt;
    _forcedAt = null;
    if (!_free ||
        (forcedAt != null && now.difference(forcedAt) < forcedTurnWindow)) {
      return false;
    }
    // Upright proves nothing, a locked screen is upright too
    if (landscape) _on = false;
    return true;
  }

  static bool _isLandscape(DeviceOrientation o) =>
      o == DeviceOrientation.landscapeLeft ||
      o == DeviceOrientation.landscapeRight;
}
