import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/volume_keys.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.kodjodevf.mangayomi.volume_keys');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('takes the buttons, passes each press, and gives them back', () async {
    VolumeKeys.debugSupported = true;
    addTearDown(() => VolumeKeys.debugSupported = null);
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final presses = <bool>[];
    await VolumeKeys.enable(VolumeKeys.reading, presses.add);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('press', 'up')),
      (_) {},
    );
    await VolumeKeys.disable(VolumeKeys.reading);
    expect(calls, ['enable', 'disable']);
    expect(presses, [true]);
  });

  test('a reader closed leaves them to the TV they were for', () async {
    VolumeKeys.debugSupported = true;
    addTearDown(() => VolumeKeys.debugSupported = null);
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> press() => messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('press', 'up')),
      (_) {},
    );

    final heard = <String>[];
    await VolumeKeys.enable(VolumeKeys.casting, (_) => heard.add('TV'));
    await VolumeKeys.enable(VolumeKeys.reading, (_) => heard.add('page'));
    await press();
    await VolumeKeys.disable(VolumeKeys.reading);
    await VolumeKeys.disable(VolumeKeys.reading);
    await press();
    expect(heard, ['page', 'TV']);
    expect(calls, isNot(contains('disable')));

    await VolumeKeys.disable(VolumeKeys.casting);
    expect(calls.last, 'disable');
  });

  test('off a phone, nothing is asked of the platform', () async {
    VolumeKeys.debugSupported = false;
    addTearDown(() => VolumeKeys.debugSupported = null);
    var asked = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked = true;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await VolumeKeys.enable(VolumeKeys.reading, (_) {});
    await VolumeKeys.disable(VolumeKeys.reading);
    expect(asked, isFalse);
  });
}
