import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void mockConnectivity(
  TestDefaultBinaryMessenger messenger, [
  List<String> Function()? answer,
]) {
  const channel = MethodChannel('dev.fluttercommunity.plus/connectivity');
  messenger.setMockMethodCallHandler(
    channel,
    (_) async => answer?.call() ?? ['wifi'],
  );
  const changes = MethodChannel(
    'dev.fluttercommunity.plus/connectivity_status',
  );
  messenger.setMockMethodCallHandler(changes, (_) async => null);
  addTearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(changes, null);
  });
}
