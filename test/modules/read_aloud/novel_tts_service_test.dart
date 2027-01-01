import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/sentences.dart';
import 'package:mangayomi/modules/read_aloud/speech_engine.dart';
import 'package:mangayomi/modules/read_aloud/speech_html.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';
import 'package:mangayomi/modules/read_aloud/speech_rules.dart';
import 'package:mangayomi/modules/read_aloud/system_speech_engine.dart';
import 'package:mangayomi/services/now_playing.dart';
import 'package:mangayomi/services/volume_keys.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_speech_engine.dart';
import '../../support/lock_screen.dart';
import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_paths.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  FlutterSecureStorage.setMockInitialValues({});
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  void plugin(Future<Object?> Function(MethodCall call)? handler) => binding
      .defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('flutter_tts'), handler);

  group('paragraphs', () {
    test('a <br> and text beside blocks each make a paragraph', () {
      expect(
        extractParagraphs(
          '<div id="readerViewContent">Line one.<br>Line two.<br><br>Line three.</div>',
        ),
        ['Line one.', 'Line two.', 'Line three.'],
      );
      expect(
        extractParagraphs(
          '<div id="readerViewContent">Intro<p>para</p> tail</div>',
        ),
        ['Intro', 'para', 'tail'],
      );
    });

    test('highlighting numbers the same paragraphs', () {
      const html = '<div id="readerViewContent">One<br>Two<p>Three</p></div>';
      final (marked, count) = highlightHtml(html, 1);
      expect(count, extractParagraphs(html).length);
      expect(
        RegExp(
          r'data-tts-index="1"[^>]*data-tts-active|data-tts-active[^>]*data-tts-index="1"',
        ).hasMatch(marked),
        isTrue,
      );
      expect(marked, contains('Two'));
    });
  });

  test('a skip lands on a sentence, else a word, and always moves', () {
    expect(speechJump(['一二三四。五六七八。'], 0, 0, 15), (0, 5));
    expect(speechJump(['一二三四五六七八九十'], 0, 0, 12), (0, 4));
    const words = ['Hello wonderful world today'];
    expect(speechJump(words, 0, 0, 10), (0, 6));
    expect(speechJump(words, 0, 26, -3), (0, 22));
    expect(speechJump(words, 0, 22, -2), (0, 16));
    expect(speechJump(['Internationalization'], 0, 0, 5), (0, 5));
    expect(speechJump(words, 0, 3, -20), (0, 0));
    expect(speechJump(words, 0, 3, 40), isNull);
  });

  group('highlight', () {
    test('wrapped paragraphs are read once, innermost first', () {
      expect(extractParagraphs('<div><div><p>One</p><p>Two</p></div></div>'), [
        'One',
        'Two',
      ]);
    });

    test('the word is wrapped across inline markup', () {
      final (marked, _) = highlightHtml(
        '<p>Say <b>hello</b> there</p>',
        0,
        wordStart: 4,
        wordEnd: 9,
      );
      expect(marked, contains('<span data-tts-word="true">hello</span>'));
    });
  });

  group('reading', () {
    late FakeEngine engine;
    late NovelTtsService tts;
    late List<(int, int, int)> places;
    setUp(() {
      debugPlatformOverride = TargetPlatform.windows;
      plugin((_) async => null);
      engine = FakeEngine();
      tts = NovelTtsService(engine: engine, cloud: () async => null);
      places = [];
      tts.paragraphIndexStream.listen((i) => places.add((i, 0, 0)));
      tts.wordProgressStream.listen(
        (w) => places.add((w.paragraphIndex, w.startOffset, w.endOffset)),
      );
    });
    tearDown(() async {
      await tts.stop();
      plugin(null);
      debugPlatformOverride = null;
    });

    Future<void> start(
      List<String> paragraphs, {
      int index = 0,
      int offset = 0,
      Object? id,
    }) async {
      await tts.start(
        SpeechPart(paragraphs, index: index, offset: offset, id: id),
      );
      await settle();
    }

    String lastSpoken() =>
        engine.spoken.last.text.substring(engine.spoken.last.from);

    test(
      'dialogue is read in its own voice, marked in the paragraph',
      () async {
        final other = FakeEngine();
        tts = NovelTtsService(engine: engine, cloud: () async => other);
        tts.wordProgressStream.listen(
          (w) => places.add((w.paragraphIndex, w.startOffset, w.endOffset)),
        );
        tts.setVoices(
          const {
            'en': {'name': 'me', 'locale': 'en-US'},
          },
          const {
            'en': {'engine': 'azure', 'name': 'him', 'locale': 'en-US'},
          },
        );
        tts.setLanguage('en');
        await start(['He said, “Go now.” She went.', 'Then.']);
        expect(lastSpoken(), 'He said, ');
        expect(other.upcoming.map((t) => t.text), ['“Go now.”']);
        engine.end();
        await settle();
        expect(other.spoken.last.text, '“Go now.”');
        expect(other.voices, ['him']);
        other.hear('now');
        await settle();
        expect(places.last, (0, 13, 16));
        await tts.pause(hold: false);
        await tts.resume();
        await settle();
        expect(other.spoken.last.from, 4);
        other.end();
        await settle();
        expect(lastSpoken(), ' She went.');
        await tts.skipPrevious();
        await settle();
        expect(other.spoken.last.text, '“Go now.”');
      },
    );

    test('the pace is measured by the piece that was said', () async {
      var now = DateTime(2000);
      tts = NovelTtsService(
        engine: engine,
        now: () => now,
        cloud: () async => FakeEngine(),
      );
      tts.setVoices(
        const {
          'en': {'name': 'me', 'locale': 'en-US'},
        },
        const {
          'en': {'engine': 'azure', 'name': 'him', 'locale': 'en-US'},
        },
      );
      tts.setLanguage('en');
      await start(['Abcd efgh ijkl mnop. “${'Abcd efgh. ' * 20}”']);
      now = now.add(const Duration(seconds: 4));
      engine.end();
      await settle();
      expect(tts.pace, closeTo(5, 1));
    });

    test('goes through the paragraphs, then on to the next part', () async {
      final asked = <bool>[];
      final next = Completer<SpeechPart?>();
      tts.onEnd = (skipped) {
        asked.add(skipped);
        return next.future;
      };
      await start(['One.', 'Two.'], id: 1);
      engine.end();
      await settle();
      expect(lastSpoken(), 'Two.');
      engine.end();
      await settle();
      expect(asked, [false]);
      expect(tts.state, TtsState.playing);
      expect(tts.part?.id, 1);
      next.complete(const SpeechPart(['Three.'], id: 2));
      await settle();
      expect(lastSpoken(), 'Three.');
      expect(tts.part?.id, 2);
      expect(places, [(0, 0, 0), (1, 0, 0), (0, 0, 0)]);
      tts.onEnd = (_) async => null;
      engine.end();
      await settle();
      expect(tts.state, TtsState.stopped);
      expect(tts.part, isNull);
    });

    test('a stop, or another start, while starting leaves one voice', () async {
      final first = tts.start(const SpeechPart(['One.']));
      final stopped = tts.stop();
      await Future.wait([first, stopped]);
      await settle();
      expect(engine.spoken, isEmpty);
      expect(tts.state, TtsState.stopped);

      unawaited(tts.start(const SpeechPart(['Two.'])));
      await start(['Three.']);
      expect(engine.spoken.single.text, 'Three.');
    });

    test('started paused it is silent, and a play before the voices are known '
        'goes on', () async {
      final known = Completer<Object?>();
      plugin(
        (call) => call.method == 'getVoices' ? known.future : Future.value(),
      );
      addTearDown(() => plugin((_) async => null));
      final started = tts.start(
        const SpeechPart(['One.', 'Two.'], index: 1),
        paused: true,
      );
      await settle();
      expect((tts.state, tts.currentIndex), (TtsState.paused, 1));
      unawaited(tts.resume());
      await settle();
      known.complete(const <Object?>[]);
      await started;
      await settle();
      expect((tts.state, engine.speaking), (TtsState.playing, true));
      expect(engine.spoken.map((s) => s.text), ['Two.']);
    });

    test('what a stop overtakes cannot bring the voice back', () async {
      final next = Completer<SpeechPart?>();
      tts.onEnd = (_) => next.future;
      await start(['One.']);
      engine.end();
      await settle();
      await tts.stop();
      next.complete(const SpeechPart(['Two.']));
      await settle();
      expect(engine.spoken.single.text, 'One.');
      expect(tts.state, TtsState.stopped);
    });

    test('a next part that fails to load pauses; play asks again', () async {
      final errors = <String>[];
      final sub = tts.errorStream.listen(errors.add);
      final asked = <bool>[];
      tts.onEnd = (skipped) async {
        asked.add(skipped);
        if (asked.length < 3) throw 'offline';
        return const SpeechPart(['Two.']);
      };
      await start(['One.']);
      engine.end();
      await settle();
      expect((tts.state, tts.part != null), (TtsState.paused, true));
      await tts.resume();
      await settle();
      expect(errors, ['offline', 'offline']);
      expect(tts.state, TtsState.paused);
      expect(engine.spoken.length, 1);
      await tts.resume();
      await settle();
      await sub.cancel();
      expect((tts.state, lastSpoken()), (TtsState.playing, 'Two.'));
      expect(places, [(0, 0, 0), (0, 0, 0)]);
    });

    final long = 'Abcd efgh ijkl mno. ' * 8;

    test('skips by the seconds at the pace the voice is heard at', () async {
      var now = DateTime(2000);
      tts = NovelTtsService(
        engine: engine,
        now: () => now,
        cloud: () async => null,
      );
      await start([long, long]);
      engine.hear('Abcd');
      now = now.add(const Duration(seconds: 22));
      engine.hear('ijkl', 100);
      await tts.skipBy(const Duration(seconds: -10));
      await settle();
      expect((tts.currentIndex, engine.spoken.last.from), (0, 60));
      tts.setSpeed(2);
      await tts.skipBy(const Duration(seconds: 10));
      await settle();
      expect((tts.currentIndex, engine.spoken.last.from), (1, 0));
    });

    test(
      'skipping back stops at the start, and past the end goes on',
      () async {
        final asked = <bool>[];
        tts.onEnd = (skipped) async {
          asked.add(skipped);
          return const SpeechPart(['Next.']);
        };
        await start(['One two.', 'Three.']);
        await tts.skipBy(const Duration(seconds: -10));
        await settle();
        expect(engine.spoken.length, 1);
        expect(asked, isEmpty);
        await tts.pause();
        await tts.skipBy(const Duration(seconds: 10));
        await settle();
        expect(asked, [true]);
        expect(tts.state, TtsState.paused);
        expect(tts.paragraphs, ['Next.']);
      },
    );

    test('the lock screen has skip beside the sentence buttons', () async {
      debugPlatformOverride = TargetPlatform.iOS;
      const channel = MethodChannel('com.kodjodevf.mangayomi.now_playing');
      final messenger = binding.defaultBinaryMessenger;
      var shown = const <Object?, Object?>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'update') shown = call.arguments as Map;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await start([long]);
      expect(
        shown['commands'],
        unorderedEquals([
          'play',
          'pause',
          'toggle',
          'skip',
          'next',
          'previous',
        ]),
      );
      expect(shown['skip'], 10);
      tts.setSkipAmount(const Duration(seconds: 4));
      expect(shown['skip'], 4);
      await pressLockScreen(messenger, 'skipForward', 4);
      await settle();
      expect(engine.spoken.last.from, 60);
    });

    test('a second interruption before the first ends still resumes', () async {
      debugPlatformOverride = TargetPlatform.android;
      const channel = MethodChannel('com.kodjodevf.mangayomi.now_playing');
      final messenger = binding.defaultBinaryMessenger;
      final asked = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        asked.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await start([long]);
      for (final name in ['interrupted', 'interrupted', 'resume']) {
        await pressLockScreen(messenger, name);
        await settle();
      }
      expect(tts.state, TtsState.playing);
      expect(asked, contains('wait'));
    });

    test('one that never ended is not gone on after a later one', () async {
      debugPlatformOverride = TargetPlatform.android;
      const channel = MethodChannel('com.kodjodevf.mangayomi.now_playing');
      final messenger = binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await start([long]);
      Future<void> press(String name) async {
        await pressLockScreen(messenger, name);
        await settle();
      }

      await press('interrupted');
      await tts.resume();
      await settle();
      await tts.pause();
      await settle();
      await press('interrupted');
      await press('resume');
      expect(tts.state, TtsState.paused);
    });

    test('a video taking over has the sound to itself at once', () async {
      debugPlatformOverride = TargetPlatform.iOS;
      const channel = MethodChannel('com.kodjodevf.mangayomi.now_playing');
      final messenger = binding.defaultBinaryMessenger;
      final session = <Object?>[], movies = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'spokenAudio') session.add(call.arguments);
        if (call.method == 'video') movies.add(call.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final video = Object();
      Future<void> play() async {
        NowPlaying.claim(video, (_, _) {}, video: true);
        await settle();
        await settle();
      }

      await start(['One.', 'Two.']);
      await play();
      expect((tts.state, engine.speaking), (TtsState.paused, false));
      expect(session, [true, false]);

      NowPlaying.release(video);
      await tts.resume();
      await settle();
      await tts.pause();
      expect((lastSpoken(), engine.speaking), ('One.', true));
      await play();
      expect(engine.speaking, isFalse);
      expect(session, [true, false, true, false]);

      final next = Object();
      movies.clear();
      NowPlaying.claim(next, (_, _) {}, video: true);
      NowPlaying.release(video);
      expect(movies, [true]);
      NowPlaying.release(next, toNextVideo: true);
      expect(movies, [true]);
      NowPlaying.endVideo();
      expect(movies, [true, false]);
    });

    test('a word said over a paused voice leaves it its place', () async {
      var said = 0;
      Future<void> say() =>
          tts.speakWord('word', 'en', recording: () async => ++said > 0);
      await start(['One here.', 'Two.']);
      engine.hear('here');
      await say();
      expect(said, 0);
      await tts.pause();
      await say();
      expect(said, 1);
      await tts.resume();
      await settle();
      expect((engine.spoken.length, lastSpoken()), (2, 'here.'));
    });

    test(
      'waits for a word looked up, and goes on unless paused since',
      () async {
        await start(['One here.', 'Two.']);
        tts.wait();
        await settle();
        expect((tts.state, tts.waiting), (TtsState.paused, true));
        await tts.speakWord('here', 'en', recording: () async => true);
        tts.goOn();
        await settle();
        expect((tts.state, tts.waiting), (TtsState.playing, false));
        final said = <Object?>[];
        plugin((call) async {
          if (call.method == 'speak') said.add(call.arguments);
          return null;
        });
        final loading = Completer<bool>();
        tts.wait();
        final word = tts.speakWord(
          'here',
          'en',
          recording: () => loading.future,
        );
        tts.goOn();
        loading.complete(false);
        await word.timeout(const Duration(seconds: 1), onTimeout: () {});
        expect(said, isEmpty);
        tts.wait();
        final late = Completer<bool>();
        final ended = tts.speakWord('here', 'en', recording: () => late.future);
        await tts.endWord();
        late.complete(false);
        await ended.timeout(const Duration(seconds: 1), onTimeout: () {});
        expect(said, isEmpty);
        tts.goOn();
        tts.wait();
        await tts.pause(hold: false);
        tts.goOn();
        expect(tts.state, TtsState.paused);
      },
    );

    test('⏭ steps a sentence at a time, as often as pressed', () async {
      await start(['One here. Two there. Three.', 'Four.']);
      engine.hear('One');
      unawaited(tts.skipNext());
      unawaited(tts.skipNext());
      await settle();
      expect(lastSpoken(), 'Three.');
      expect(engine.spoken.length, 2);
      await tts.skipNext();
      await settle();
      expect((tts.currentIndex, lastSpoken()), (1, 'Four.'));
    });

    test('⏮ starts the sentence over, then goes back one', () async {
      await start(['One. Two.', 'Three is the third one.']);
      await tts.skipNext();
      await tts.skipNext();
      await settle();
      for (final w in ['Three', 'is', 'the']) {
        engine.hear(w);
      }
      await tts.skipPrevious();
      await settle();
      expect((tts.currentIndex, engine.spoken.last.from), (1, 0));
      await tts.skipPrevious();
      await settle();
      expect((tts.currentIndex, lastSpoken()), (0, 'Two.'));
      await tts.skipPrevious();
      await tts.skipPrevious();
      await settle();
      expect((tts.currentIndex, lastSpoken()), (0, 'One. Two.'));
    });

    test('paused, ⏮ goes to the start, then back one, however long it '
        'waits', () async {
      var now = DateTime(2026);
      tts = NovelTtsService(
        engine: engine,
        now: () => now,
        cloud: () async => null,
      );
      await start(['One. Two is here.']);
      await tts.skipNext();
      await settle();
      now = now.add(const Duration(seconds: 4));
      await tts.pause();
      await tts.skipPrevious();
      expect(tts.spoken.startOffset, 5);
      now = now.add(const Duration(minutes: 1));
      await tts.skipPrevious();
      expect((tts.spoken.startOffset, tts.state), (-1, TtsState.paused));
    });

    test('paused, ⏭ past the end opens the next part paused', () async {
      tts.onEnd = (skipped) async => SpeechPart(['Two.'], id: skipped);
      await start(['One.']);
      await tts.pause();
      await tts.skipNext();
      await settle();
      expect((tts.state, tts.part?.id), (TtsState.paused, true));
      expect(engine.spoken.length, 1);
      await tts.resume();
      await settle();
      expect(lastSpoken(), 'Two.');
    });

    test('a held pause goes on where it was', () async {
      await start(['One two.', 'Three.']);
      engine.hear('two');
      expect(VolumeKeys.heard.value, isTrue);
      await tts.pause();
      expect(tts.state, TtsState.paused);
      expect(VolumeKeys.heard.value, isFalse);
      await tts.resume();
      await settle();
      expect(VolumeKeys.heard.value, isTrue);
      expect(engine.spoken.length, 1);
      engine.end();
      await settle();
      expect(lastSpoken(), 'Three.');
    });

    test('a pause the engine cannot hold speaks on from the word', () async {
      engine.holds = false;
      await start(['One two three.']);
      engine.hear('two');
      await tts.pause();
      expect(engine.speaking, isFalse);
      await tts.resume();
      await settle();
      expect(lastSpoken(), 'two three.');
    });

    testWidgets('a new speed speaks on from the current word', (tester) async {
      const once = Duration(milliseconds: 300);
      unawaited(tts.start(const SpeechPart(['One two three.'])));
      await tester.pump();
      engine.hear('two');
      tts.setSpeed(1.5);
      tts.setSpeed(2);
      await tester.pump(once);
      expect(engine.spoken.length, 2);
      expect((lastSpoken(), engine.spoken.last.rate), ('two three.', 2));
      engine.hear('three');
      unawaited(tts.pause());
      await tester.pump();
      tts.setSpeed(1);
      await tester.pump(once);
      expect(engine.spoken.length, 2);
      unawaited(tts.resume());
      await tester.pump();
      expect((lastSpoken(), engine.spoken.last.rate), ('three.', 1));
      tts.setSpeed(2);
      unawaited(tts.start(const SpeechPart(['Four.'])));
      await tester.pump();
      await tester.pump(once);
      expect(engine.spoken.length, 4);
      unawaited(tts.stop());
      await tester.pump();
    });

    testWidgets('a long pause lets go of the audio and speaks on after it', (
      tester,
    ) async {
      unawaited(tts.start(const SpeechPart(['One two three.'])));
      await tester.pump();
      engine.hear('two');
      unawaited(tts.pause());
      await tester.pump(const Duration(seconds: 29));
      expect(engine.speaking, isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(engine.speaking, isFalse);
      expect(tts.state, TtsState.paused);
      unawaited(tts.resume());
      await tester.pump();
      expect(lastSpoken(), 'two three.');
      unawaited(tts.stop());
      await tester.pump();
    });

    test('the system cutting the voice off pauses it', () async {
      await start(['One two.']);
      engine.hear('two');
      engine.end(whole: false);
      await settle();
      expect(tts.state, TtsState.paused);
      await tts.resume();
      await settle();
      expect(lastSpoken(), 'two.');
    });

    test('an engine that fails is reported; play tries again', () async {
      final errors = <String>[];
      final sub = tts.errorStream.listen(errors.add);
      engine.failure = const SpeechEngineError('no engine');
      await start(['One.']);
      await sub.cancel();
      expect(errors, ['no engine']);
      expect(tts.state, TtsState.paused);
      engine.failure = null;
      await tts.resume();
      await settle();
      expect((tts.state, lastSpoken()), (TtsState.playing, 'One.'));
    });

    test('rules change what is said, not what is marked', () async {
      tts.setRules([const SpeechRule(find: 'Dr.', replace: 'Doctor')]);
      await start(['Dr. Li ran.'], offset: 4);
      expect(lastSpoken(), 'Li ran.');
      engine.hear('Li');
      engine.hear('ran');
      await settle();
      expect(places, [(0, 4, 6), (0, 4, 6), (0, 7, 10)]);
      tts.setRules([const SpeechRule(find: 'One.', replace: '')]);
      await start(['One.', 'Two.']);
      expect(lastSpoken(), 'Two.');
    });
  });

  group('a cloud voice', () {
    late FakeEngine local, cloud;
    late NovelTtsService tts;
    late List<String> fallbacks, errors;
    var hasKey = true;
    const ava = {
      'en': {
        'engine': 'azure',
        'name': 'en-US-AvaMultilingualNeural',
        'locale': 'en-US',
      },
    };

    setUp(() {
      debugPlatformOverride = TargetPlatform.windows;
      plugin((_) async => null);
      hasKey = true;
      local = FakeEngine();
      cloud = FakeEngine();
      tts =
          NovelTtsService(
              engine: local,
              cloud: () async => hasKey ? cloud : null,
            )
            ..setLanguage('en')
            ..setVoices(ava);
      fallbacks = [];
      errors = [];
      tts.fallbackStream.listen(fallbacks.add);
      tts.errorStream.listen(errors.add);
    });
    tearDown(() async {
      await tts.stop();
      plugin(null);
      debugPlatformOverride = null;
    });

    Future<void> start(List<String> paragraphs, {String scope = ''}) async {
      await tts.start(SpeechPart(paragraphs, scope: scope));
      await settle();
    }

    test('reads the languages it has a voice for', () async {
      await start(['One two.', 'Three.']);
      expect(cloud.spoken.single.text, 'One two.');
      expect(cloud.voices.single, 'en-US-AvaMultilingualNeural');
      expect(local.spoken, isEmpty);
      cloud.hear('two');
      tts.setLanguage('ja');
      await waitUntil(() => local.speaking);
      expect(cloud.speaking, isFalse);
      expect(
        (local.spoken.single.text, local.spoken.single.from),
        ('One two.', 4),
      );
      tts
        ..setVoices({})
        ..setLanguage('zh');
      await waitUntil(() => cloud.speaking);
      expect(local.speaking, isFalse);
      expect(cloud.voices.last, 'zh-CN-XiaoxiaoNeural');
      tts.setVoices({
        'zh': {'name': 'Meijia', 'locale': 'zh-TW'},
      });
      await waitUntil(() => local.speaking);
      expect(cloud.speaking, isFalse);
      expect(fallbacks, isEmpty);
    });

    test('a sample in the voice that reads is heard', () async {
      await start(['One.', 'Two.']);
      final sample = tts.sample(
        'This is how I sound.',
        locale: 'en-US',
        voice: ava['en'],
        rate: 1,
        pitch: 1,
      );
      await waitUntil(() => cloud.spoken.length == 2);
      expect((tts.waiting, cloud.held), (true, false));
      await tts.endSample();
      await sample;
      await waitUntil(() => cloud.spoken.length == 3);
      expect(cloud.spoken.last.text, 'One.');
    });

    test('what the system says over it ends as it reads on', () async {
      final calls = <String>[];
      plugin((call) async {
        calls.add(call.method);
        return call.method == 'speak' ? 1 : null;
      });
      await start(['One.', 'Two.']);
      tts.wait();
      final said = tts.speakWord('An answer.', 'en');
      await waitUntil(() => calls.lastOrNull == 'speak');
      tts.goOn();
      await tts.endWord();
      await said;
      expect(calls.last, 'stop');
      expect((tts.state, cloud.speaking), (TtsState.playing, true));
    });

    test('without a key the system reads, until there is one', () async {
      hasKey = false;
      await start(['One.']);
      expect(local.spoken.length, 1);
      hasKey = true;
      tts.retryCloud();
      await waitUntil(() => cloud.speaking);
      expect(local.speaking, isFalse);
    });

    test('when it fails the system reads on from the word', () async {
      await start(['One two.', 'Three.']);
      cloud.hear('two');
      cloud.fail(const SpeechEngineError('no network'));
      await settle();
      expect(fallbacks, ['no network']);
      expect(
        (local.spoken.single.text, local.spoken.single.from),
        ('One two.', 4),
      );
      expect(tts.state, TtsState.playing);
      local.end();
      await settle();
      expect(local.spoken.last.text, 'Three.');
      expect(cloud.spoken.length, 1);
      tts.onEnd = (_) async => const SpeechPart(['Four.']);
      local.end();
      await settle();
      expect(cloud.spoken.last.text, 'Four.');
      expect(fallbacks.length, 1);
      expect(errors, isEmpty);
    });

    test('play asks a cloud voice that failed again', () async {
      local.holds = false;
      await start(['One two.']);
      cloud.fail(const SpeechEngineError('no network'));
      await settle();
      expect(local.speaking, isTrue);
      await tts.pause();
      await tts.resume();
      await settle();
      expect((local.speaking, cloud.speaking), (false, true));
    });

    test("the system's own failure pauses the voice", () async {
      local.failure = const SpeechEngineError('no engine');
      await start(['One.']);
      cloud.fail(const SpeechEngineError('no network'));
      await settle();
      expect(fallbacks, ['no network']);
      expect(errors, ['no engine']);
      expect(tts.state, TtsState.paused);
    });

    test('is told what comes next, across texts, rules applied', () async {
      tts.setRules([const SpeechRule(find: 'Dr.', replace: 'Doctor')]);
      await start(['One.', 'Dr. Two.'], scope: 'book/1');
      expect(cloud.upcoming, [(text: 'Doctor Two.', scope: 'book/1')]);
      expect(cloud.kept, {'book/1'});
      tts.ahead = const SpeechPart(['Three.', 'Four.'], scope: 'book/2');
      expect(cloud.kept, {'book/1', 'book/2'});
      const next = [
        (text: 'Three.', scope: 'book/2'),
        (text: 'Four.', scope: 'book/2'),
      ];
      expect(cloud.upcoming.skip(1), next);
      cloud.end();
      await settle();
      expect(cloud.upcoming, next);
      tts.onEnd = (_) async => const SpeechPart(['Three.'], scope: 'book/2');
      cloud.end();
      await settle();
      expect(cloud.upcoming, isEmpty);
      expect(cloud.kept, {'book/2'});
    });
  });

  group('the system voices', () {
    final calls = <(String, Object?)>[];
    late SystemSpeechEngine engine;

    Future<void> platform(String method, [Object? arguments]) =>
        binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter_tts',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, arguments),
          ),
          (_) {},
        );

    setUp(() {
      debugPlatformOverride = TargetPlatform.windows;
      calls.clear();
      engine = SystemSpeechEngine();
      plugin((call) async {
        calls.add((call.method, call.arguments));
        if (call.method != 'getVoices') return 1;
        return [
          {'name': 'Lili', 'locale': 'zh-CN', 'quality': 'default'},
          {'name': 'Tingting', 'locale': 'zh-CN', 'quality': 'enhanced'},
        ];
      });
    });
    tearDown(() {
      plugin(null);
      debugPlatformOverride = null;
    });

    List<String> said() => [
      for (final (method, text) in calls)
        if (method == 'speak') '$text',
    ];
    Future<bool> speak(String text, {void Function(int, int)? onWord}) =>
        engine.speak(text, voice: '', rate: 1, pitch: 1, onWord: onWord);

    test('read in the best voice for the language', () async {
      final tts = NovelTtsService(engine: engine, cloud: () async => null)
        ..setLanguage('zh');
      await tts.speak('<p>一</p>');
      await settle();
      final methods = [for (final (method, _) in calls) method];
      expect(methods, containsAllInOrder(['setLanguage', 'setVoice', 'speak']));
      final voice = calls.firstWhere((c) => c.$1 == 'setVoice').$2 as Map;
      expect(voice['name'], 'Tingting');
      unawaited(tts.stop());
    });

    test(
      "Apple's poor voices are not offered, nor used if once kept",
      () async {
        debugPlatformOverride = TargetPlatform.iOS;
        final tts = NovelTtsService(engine: engine, cloud: () async => null)
          ..setVoices({
            'zh': {'name': 'Lili', 'locale': 'zh-CN'},
          });
        expect(
          [for (final v in await tts.getVoices()) v['name']],
          ['Tingting'],
        );
        unawaited(tts.speakWord('一', 'zh'));
        await settle();
        final voice = calls.firstWhere((c) => c.$1 == 'setVoice').$2 as Map;
        expect(voice['name'], 'Tingting');
        await engine.stop();
      },
    );

    test('a word is written for a card while a paused text is held', () async {
      useTestFolders();
      debugPlatformOverride = TargetPlatform.iOS;
      plugin((call) async {
        calls.add((call.method, call.arguments));
        switch (call.method) {
          case 'synthesizeToFile':
            final file = (call.arguments as Map)['fileName'] as String;
            File(file).writeAsBytesSync([1, 2]);
          case 'stop':
            unawaited(platform('speak.onCancel'));
        }
        return call.method == 'getVoices' ? const <Object>[] : 1;
      });
      final tts = NovelTtsService(cloud: () async => null);
      await tts.start(const SpeechPart(['One here.']));
      await waitUntil(() => said().length == 1);
      tts.wait();
      await waitUntil(() => calls.any((c) => c.$1 == 'pause'));
      await settle();
      tts.setSpeed(1.5);
      expect((await tts.wordFile('here', 'en'))?.bytes, [1, 2]);
      tts.goOn();
      await waitUntil(() => said().length == 2);
      unawaited(tts.stop());
    });

    test('the next text waits for the last one to end', () async {
      final first = speak('One.');
      await settle();
      final second = speak('Two.');
      await settle();
      expect(await first, isFalse);
      expect(said(), ['One.']);
      await platform('speak.onCancel');
      await settle();
      expect(said(), ['One.', 'Two.']);
      await platform('speak.onComplete');
      expect(await second, isTrue);
    });

    test('a platform that reports no end holds nothing up', () async {
      unawaited(speak('One.'));
      await settle();
      unawaited(speak('Two.'));
      await waitUntil(() => said().length == 2);
      expect(said(), ['One.', 'Two.']);
    });

    testWidgets("a refusal is said in the app's language", (tester) async {
      await tester.pumpWidget(
        testApp(
          const Scaffold(),
          locale: const Locale('zh'),
          navigatorKey: navigatorKey,
        ),
      );
      plugin((call) async => call.method == 'speak' ? 0 : 1);
      Object? failure;
      unawaited(speak('One.').then((_) {}, onError: (Object e) => failure = e));
      await tester.pumpAndSettle();
      expect((failure! as SpeechEngineError).message, '系统未接受该文本。');
    });

    test('an Android phone without a voice says so', () async {
      debugPlatformOverride = TargetPlatform.android;
      var engines = const <String>[];
      plugin((call) async {
        calls.add((call.method, call.arguments));
        return call.method == 'getEngines' ? engines : 1;
      });
      await expectLater(
        speak('One.'),
        throwsA(
          isA<SpeechEngineError>().having(
            (e) => e.message,
            'message',
            'No voice is installed on this device.',
          ),
        ),
      );
      expect(said(), isEmpty);

      engines = const ['com.google.android.tts'];
      final spoken = speak('One.');
      await settle();
      expect(said(), hasLength(1));
      await platform('speak.onComplete');
      expect(await spoken, isTrue);
    });

    test('words are placed in the text, also in what is left of it', () async {
      final words = <(int, int)>[];
      final done = engine.speak(
        'One two three.',
        from: 4,
        voice: '',
        rate: 1,
        pitch: 1,
        onWord: (start, end) => words.add((start, end)),
      );
      await settle();
      Future<void> word(String text, int start, int end) =>
          platform('speak.onProgress', {
            'text': text,
            'start': '$start',
            'end': '$end',
            'word': text.substring(start, end),
          });
      await word('two three.', 0, 3);
      await word('One', 0, 3);
      await word('three.', 0, 5);
      expect(words, [(4, 7), (8, 13)]);
      await platform('speak.onComplete');
      expect(await done, isTrue);
    });

    test("speeds are the platform's own rates", () {
      double rate(TargetPlatform platform, double speed) {
        debugDefaultTargetPlatformOverride = platform;
        final rate = SystemSpeechEngine.platformRate(speed);
        debugDefaultTargetPlatformOverride = null;
        return rate;
      }

      const ios = TargetPlatform.iOS;
      expect(rate(ios, 1), 0.5);
      expect(rate(ios, 2), closeTo(0.68, 0.01));
      expect([rate(ios, 0.2), rate(ios, 9)], [0, 1]);
      expect(rate(TargetPlatform.android, 1.5), 0.75);
      expect(rate(TargetPlatform.windows, 1.5), 1);
    });
  });
}
