import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

TargetPlatform? _platformOverride;

@visibleForTesting
set debugPlatformOverride(TargetPlatform? value) => _platformOverride = value;

bool _isPlatform(TargetPlatform platform, bool host) =>
    _platformOverride == null ? host : _platformOverride == platform;

bool get isDesktop => switch (_platformOverride) {
  null => Platform.isMacOS || Platform.isLinux || Platform.isWindows,
  final p =>
    p == TargetPlatform.macOS ||
        p == TargetPlatform.linux ||
        p == TargetPlatform.windows,
};

bool get isMobile => switch (_platformOverride) {
  null => Platform.isAndroid || Platform.isIOS,
  final p => p == TargetPlatform.android || p == TargetPlatform.iOS,
};

bool get isApple => switch (_platformOverride) {
  null => Platform.isMacOS || Platform.isIOS,
  final p => p == TargetPlatform.macOS || p == TargetPlatform.iOS,
};

bool get isIOS => _isPlatform(TargetPlatform.iOS, Platform.isIOS);

String get mobileSystem => isIOS ? 'iOS' : 'Android';

bool get isAndroid => _isPlatform(TargetPlatform.android, Platform.isAndroid);

bool get isWindows => _isPlatform(TargetPlatform.windows, Platform.isWindows);

bool get isMacOS => _isPlatform(TargetPlatform.macOS, Platform.isMacOS);

bool get isLinux => _isPlatform(TargetPlatform.linux, Platform.isLinux);

bool get mihonRuntimeAvailable => switch (_platformOverride) {
  null => !Platform.isIOS,
  final p => p != TargetPlatform.iOS,
};

final bool isLinuxWayland =
    Platform.isLinux && isWaylandSession(Platform.environment);

@visibleForTesting
bool isWaylandSession(Map<String, String> environment) {
  final backends = environment['GDK_BACKEND']?.trim() ?? '';
  if (backends.isNotEmpty) {
    final first = backends.split(',').first.trim();
    if (first != 'wayland' && first != '*') return false;
  }
  return (environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty;
}

String deviceWord(BuildContext context) => isIOS
    ? MediaQuery.sizeOf(context).shortestSide < 600
          ? 'iphone'
          : 'ipad'
    : isDesktop
    ? 'computer'
    : 'other';

bool get readAloudAvailable =>
    !_isPlatform(TargetPlatform.linux, Platform.isLinux);

class FloatingNavigationScope extends InheritedWidget {
  const FloatingNavigationScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  final bool enabled;

  static bool enabledOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<FloatingNavigationScope>()
          ?.enabled ??
      false;

  @override
  bool updateShouldNotify(FloatingNavigationScope oldWidget) =>
      enabled != oldWidget.enabled;
}

bool _isTvDetected = false;

bool? _isTvOverride;

bool get isTv => _isTvOverride ?? _isTvDetected;

@visibleForTesting
set debugIsTvOverride(bool? value) => _isTvOverride = value;

Future<void> initIsTv() async {
  if (!Platform.isAndroid) return;
  try {
    const channel = MethodChannel('com.kodjodevf.mangayomi.device');
    _isTvDetected = (await channel.invokeMethod<bool>('isTv')) ?? false;
  } catch (_) {
    _isTvDetected = false;
  }
  if (kDebugMode) {
    debugPrint('[platform] isTv = $isTv');
  }
}

String get deviceKind => isTv ? 'tv' : (isMobile ? 'phone' : 'computer');

double tvHorizontalSafeInset(BuildContext context) {
  if (!isTv) return 0;
  return (MediaQuery.sizeOf(context).width * 0.05).clamp(24.0, 64.0);
}

EdgeInsets tvOverscanHorizontalInsets(BuildContext context) =>
    EdgeInsets.symmetric(horizontal: tvHorizontalSafeInset(context));

EdgeInsets pageBottomInsets(BuildContext context) => EdgeInsets.only(
  bottom:
      MediaQuery.paddingOf(context).bottom +
      (FloatingNavigationScope.enabledOf(context) ? 8 : 0),
);

EdgeInsets pageInsets(BuildContext context) =>
    tvOverscanHorizontalInsets(context) + pageBottomInsets(context);

/// iOS status bar tap only scrolls the Scaffold's primary controller
Widget scrollsByClock(ScrollController list, {required Widget page}) =>
    PrimaryScrollController(
      controller: list,
      automaticallyInheritForPlatforms: const {},
      child: page,
    );
