// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/cast/airplay.dart';
import 'package:mangayomi/modules/cast/cast_platform.dart';
import 'package:mangayomi/modules/cast/casting.dart';

const _load = CastLoad(
  url: 'http://10.0.0.2/a.m3u8',
  contentType: 'application/vnd.apple.mpegurl',
  title: 'A',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a video replaced before it plays takes nothing from the next', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      CastPlatform.channel,
      (call) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(CastPlatform.channel, null),
    );
    fakeAsync((async) {
      final target = AirPlayTarget('TV');
      final ends = <String>[];
      void load(String name) => target
          .load(_load)
          .then(
            (_) => ends.add('$name plays'),
            onError: (Object e) => ends.add('$name: ${e as CastException}'),
          );

      load('first');
      async.elapse(const Duration(seconds: 20));
      load('second');
      async.elapse(const Duration(seconds: 6));
      expect(ends, hasLength(1));
      expect(ends.single, contains('replaced'));

      messenger.handlePlatformMessage(
        CastPlatform.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('playback', {
            'position': 0,
            'playing': true,
            'buffering': false,
            'external': true,
            'ready': true,
          }),
        ),
        null,
      );
      async.elapse(const Duration(seconds: 30));
      expect(ends.last, 'second plays');
      target.close();
      async.flushMicrotasks();
    });
  });
}
