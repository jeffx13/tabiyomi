import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pressLockScreen(
  TestDefaultBinaryMessenger messenger,
  String name, [
  double? value,
]) => messenger.handlePlatformMessage(
  'com.kodjodevf.mangayomi.now_playing',
  const StandardMethodCodec().encodeMethodCall(
    MethodCall('command', {'name': name, 'value': value}),
  ),
  (_) {},
);
