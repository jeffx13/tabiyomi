import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/book_reader/book_reader_view.dart';
import 'package:mangayomi/providers/listening_memory.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/services/volume_keys.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import 'reader_harness.dart';

void main() {
  useReader();

  journey('the voice stopped with the app away, the page goes there and its '
      'old place is not written back', (tester) async {
    final engine = voice(tester);
    final page = await openAndShow(tester, 2);
    page.send('readFrom', {'index': 1, 'before': '', 'after': 'First'});
    await settle(tester);
    final app = tester.binding;
    Future<void> stoppedAway() async {
      app
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
      engine.end();
      await settle(tester);
      unawaited(NovelTtsService.instance.stop());
      await settle(tester);
      app
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
    }

    await stoppedAway();
    final (_, args) = page.calls.singleWhere((c) => c.$1 == 'showPlace');
    expect((args.single as Map)['after'], 'Second paragraph.');
    page.show(1, 0.5, 'anchor');
    await settle(tester);
    page.send('readFrom', {'index': 1, 'before': '', 'after': 'First'});
    await settle(tester);
    await stoppedAway();
    expect(page.calls.where((c) => c.$1 == 'showPlace').length, 2);
    await close(tester);
    expect(
      (jsonDecode(stored(2).position!) as Map)['after'],
      'Second paragraph.',
    );
    expect(history(), 2);
  });

  journey('opened by the bar it reads on, after a Retry too, and Read aloud '
      'starts at the sentence until the page is turned', (tester) async {
    final engine = voice(tester);
    await openAndShow(tester, 1);
    await close(tester);
    final heard = (
      chapterId: 2,
      place: <String, dynamic>{
        'section': '',
        'at': 0.5,
        'before': 'First paragraph. ',
        'after': 'Second paragraph.',
      },
    );
    pendingReadAloud = (heard: heard, play: true);
    platform.page = null;
    refuses[2] = 'SocketException: Connection refused';
    unawaited(router.push('/novelReaderView', extra: 2));
    await pumpUntil(tester, () => platform.page != null);
    final refused = platform.page!;
    await settle(tester);
    expect(find.byTooltip('Loading'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    refused.send('ready');
    await settle(tester);
    expect(await refused.send('section', {'index': 1}), isNull);
    refused.send('failed', {'message': 'refused'});
    await settle(tester);
    expect(find.text("Couldn't connect"), findsOneWidget);
    expect(find.byTooltip('Loading'), findsNothing);
    refuses.clear();
    platform.page = null;
    await tester.tap(find.text('Retry'));
    await pumpUntil(tester, () => platform.page != null);
    final page = platform.page!;
    page.send('ready');
    await settle(tester);
    expect(find.byTooltip('Loading'), findsOneWidget);
    expect(
      ((page.calls.single.$2.single as Map)['position'] as Map)['after'],
      'Second paragraph.',
    );
    page
      ..send('opened', opened)
      ..show(1, 0.5, 'navigation');
    await settle(tester);
    expect(engine.spoken.last.text, 'Second paragraph.');
    expect(find.byTooltip('Loading'), findsNothing);
    expect(find.byTooltip('Pause'), findsOneWidget);
    unawaited(NovelTtsService.instance.stop());
    await settle(tester);
    Map kept() => jsonDecode(stored(2).position!) as Map;
    expect((kept()['spoken'] as Map)['after'], 'Second paragraph.');

    engine.spoken.clear();
    page.send('chrome');
    await settle(tester);
    await tester.tap(find.byTooltip('Read aloud'));
    await settle(tester);
    expect(engine.spoken.last.text, 'Second paragraph.');
    unawaited(NovelTtsService.instance.stop());
    await settle(tester);
    page.show(1, 0.6, 'page');
    await settle(tester);
    expect(kept()['spoken'], isNull);
  });

  journey('opened by the bar without playing it waits at the sentence, and the '
      'cross calls it off', (tester) async {
    final engine = voice(tester);
    await openAndShow(tester, 1);
    final memory = ProviderScope.containerOf(
      tester.element(find.byType(BookReaderView)),
    ).read(listeningMemoryProvider.notifier);
    await close(tester);
    final heard = (
      chapterId: 2,
      place: <String, dynamic>{'section': '', 'after': 'Second paragraph.'},
    );
    Future<FakePage> opens() async {
      memory.keepLast(heard);
      pendingReadAloud = (heard: heard, play: false);
      platform.page = null;
      unawaited(router.push('/novelReaderView', extra: 2));
      await pumpUntil(tester, () => platform.page != null);
      await settle(tester);
      expect(find.byTooltip('Loading'), findsOneWidget);
      return platform.page!;
    }

    Future<void> comes(FakePage page) async {
      page.send('ready');
      await settle(tester);
      page
        ..send('opened', opened)
        ..show(1, 0.5, 'navigation');
      await settle(tester);
      expect(find.byTooltip('Loading'), findsNothing);
      expect(engine.spoken, isEmpty);
    }

    final called = await opens();
    await tester.tap(find.byTooltip('Stop'));
    await settle(tester);
    expect(find.byTooltip('Loading'), findsNothing);
    await comes(called);
    expect(find.byTooltip('Play'), findsNothing);
    expect(memory.state.last, isNull);
    await close(tester);

    await comes(await opens());
    await tester.tap(find.byTooltip('Play'));
    await settle(tester);
    expect(engine.spoken.last.text, 'Second paragraph.');
    unawaited(NovelTtsService.instance.stop());
    await settle(tester);
  });

  journey('after a sleep timer ran out, a way back to where it was set', (
    tester,
  ) async {
    final page = await openAndShow(tester, 2);
    final memory = ProviderScope.containerOf(
      tester.element(find.byType(BookReaderView)),
    ).read(listeningMemoryProvider.notifier);
    final slept = (
      chapterId: 1,
      place: {'section': '', 'at': 0.25, 'after': 'First paragraph.'},
    );
    memory.keepSlept(slept);
    await settle(tester);
    memory.keepSlept(null);
    await settle(tester);
    expect(find.text('Back to where the timer started'), findsNothing);
    memory.keepSlept(slept);
    await settle(tester);
    await tester.tap(find.text('Back to where the timer started'));
    await settle(tester);
    final (name, args) = page.calls.last;
    expect(name, 'showPlace');
    expect(
      ((args.single as Map)['section'], (args.single as Map)['after']),
      ('0', 'First paragraph.'),
    );
    expect(find.text('Back to where the timer started'), findsNothing);
  });

  journey("under the title's page the voice leaves the volume buttons to "
      'what is over the book', (tester) async {
    const channel = MethodChannel('com.kodjodevf.mangayomi.volume_keys');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    VolumeKeys.debugSupported = true;
    addTearDown(() {
      VolumeKeys.debugSupported = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    voice(tester);
    final page = await openAndShow(tester, 1);
    page.send('chrome');
    await settle(tester);
    await tester.tap(find.text('Novel'));
    await settle(tester);
    await VolumeKeys.enable(VolumeKeys.reading, (_) {});
    addTearDown(() => VolumeKeys.disable(VolumeKeys.reading));
    calls.clear();
    unawaited(NovelTtsService.instance.speak('<p>One.</p>'));
    await settle(tester);
    unawaited(NovelTtsService.instance.stop());
    await settle(tester);
    expect(calls, isEmpty);
  });
}
