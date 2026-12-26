import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class AppPlatformVariant extends TargetPlatformVariant {
  AppPlatformVariant(TargetPlatform platform) : super({platform});

  @override
  Future<TargetPlatform?> setUp(TargetPlatform value) {
    debugPlatformOverride = value;
    return super.setUp(value);
  }

  @override
  Future<void> tearDown(TargetPlatform value, TargetPlatform? memento) {
    debugPlatformOverride = null;
    return super.tearDown(value, memento);
  }
}

final onIPhone = AppPlatformVariant(TargetPlatform.iOS);
