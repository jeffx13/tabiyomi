import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/player/mixins/anime_sleep_mixin.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/cast/anime_cast_mixin.dart';
import 'package:mangayomi/modules/cast/cast_controller.dart';
import 'package:mangayomi/modules/cast/cast_platform.dart';
import 'package:mangayomi/modules/cast/casting.dart';
import 'package:mangayomi/modules/player/anime_stream_page.dart';
import 'package:mangayomi/modules/player/mixins/anime_episode_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_mpv_bridge_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_playback_failure_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_track_selection_mixin.dart';
import 'package:mangayomi/modules/player/utils/player_sleep.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/player/widgets/book_chapters.dart';
import 'package:mangayomi/modules/player/widgets/danmaku_layer.dart';
import 'package:mangayomi/modules/player/widgets/gesture_hint_overlay.dart';
import 'package:mangayomi/modules/player/widgets/loading_note.dart';
import 'package:mangayomi/modules/player/widgets/playback_failure_card.dart';
import 'package:mangayomi/modules/player/widgets/player_notices.dart';
import 'package:mangayomi/modules/player/widgets/player_overlay_surface.dart';
import 'package:mangayomi/modules/player/widgets/player_title.dart';
import 'package:mangayomi/modules/player/widgets/settings/settings_rows.dart';
import 'package:mangayomi/modules/player/widgets/sound_page.dart';
import 'package:mangayomi/modules/player/widgets/temporary_playback_speed_selector.dart';
import 'package:mangayomi/modules/widgets/sleep_panel.dart';
import 'package:mangayomi/modules/widgets/speed_panel.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/sleep_timer.dart';
import 'package:mangayomi/modules/widgets/locked_row.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:shiori/shiori.dart';

import '../../support/fake_window.dart';
import '../../support/player_page.dart';
import '../../support/shots.dart';
import '../../support/test_app.dart';

List<List<Object?>> _orientations(WidgetTester tester) {
  final asked = <List<Object?>>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') {
        asked.add(call.arguments as List<Object?>);
      }
      return null;
    },
  );
  return asked;
}

void _airPlays(WidgetTester tester) {
  CastPlatform.debugSupported = true;
  addTearDown(() => CastPlatform.debugSupported = null);
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(CastPlatform.channel, (call) async {
    if (call.method == 'load') {
      Timer.run(
        () => messenger.handlePlatformMessage(
          CastPlatform.channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('playback', {
              'position': 60,
              'playing': true,
              'buffering': false,
              'external': true,
              'ready': true,
            }),
          ),
          null,
        ),
      );
    }
    return null;
  });
}

const _inside = [
  ('One', 0),
  ('Two', 60000),
  ('Three', 180000),
  ('Four', 600000),
];

void main() {
  testWidgets('an episode that ends is marked and the next one opens', (
    tester,
  ) async {
    final page = await PlayerPage.open(tester);
    expect(page.mpv.opened, ['https://v.test/1']);

    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.until(() => page.players.length == 2);
    await page.until(() => page.mpv.opened.isNotEmpty);

    expect(page.mpv.opened, ['https://v.test/2']);
    expect(page.asked, [1, 2]);
    expect(page.saved(1).isRead, isTrue);
    expect(page.saved(2).isRead, isNot(isTrue));
    await page.close();
  });

  testWidgets('on a computer two quick clicks are two for a button and the '
      'full screen for the picture', (tester) async {
    useScreen(tester, const Size(1280, 720));
    final window = FakeWindow.install().asked;
    final page = await PlayerPage.open(
      tester,
      platform: TargetPlatform.windows,
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    window.clear();
    Future<void> clickTwice(Offset at) async {
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await page.settle();
    }

    await clickTwice(tester.getCenter(find.byType(AnimatedIcon)));
    expect(page.mpv.toggled, 2);
    expect(window, isEmpty);

    await clickTwice(const Offset(640, 300));
    expect(page.mpv.toggled, 2);
    expect(window, ['full screen true']);
    await page.close();
  });

  testWidgets('a failed video keeps the bar up and takes the buttons under '
      'the card away', (tester) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final host =
        tester.state(find.byType(AnimeStreamPage)) as AnimePlaybackFailureMixin;
    host.playbackFailure.value = (
      reason: 'gone',
      said: 'gone',
      retry: () {},
      other: null,
      playOther: null,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(BackButtonIcon).hitTestable(), findsOneWidget);
    expect(find.byType(AnimatedIcon).hitTestable(), findsNothing);
    expect(find.byTooltip('Next episode').hitTestable(), findsNothing);
    await page.close();
  });

  testWidgets('the gesture guide is shown without the controls under it', (
    tester,
  ) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(tester);
    page.mpv.plays(const Duration(minutes: 1));
    page.mpv.has(
      const Tracks(video: [VideoTrack('1', null, null, w: 1920, h: 1080)]),
    );
    await page.settle();
    expect(find.byType(GestureHintOverlay), findsOneWidget);
    expect(find.byType(AnimatedIcon), findsNothing);

    await tester.tapAt(const Offset(200, 400));
    await page.settle();
    expect(find.byType(GestureHintOverlay), findsNothing);
    expect(find.byType(AnimatedIcon), findsOneWidget);
    await page.close();
  });

  testWidgets('the count to the next episode never stands at 0', (
    tester,
  ) async {
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
    );
    page.mpv.plays(const Duration(minutes: 23, seconds: 59, milliseconds: 600));
    await page.settle();
    expect(find.text('Next in 1 s'), findsOneWidget);
    unawaited(page.mpv.setRate(2));
    page.mpv.plays(const Duration(minutes: 23, seconds: 30));
    await page.settle();
    expect(find.text('Next in 15 s'), findsOneWidget);

    await page.away();
    page.holdVideos();
    page.mpv.ends();
    await page.settle();
    await page.back();
    expect(find.textContaining('Next in'), findsNothing);
    await page.close();
  });

  testWidgets('a download ending leaves the screen on under a video', (
    tester,
  ) async {
    final screen = <bool>[];
    final apply = KeepAwake.apply;
    KeepAwake.apply = (on) async => screen.add(on);
    addTearDown(() => KeepAwake.apply = apply);
    final page = await PlayerPage.open(tester);
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();

    KeepAwake.hold(KeepAwake.downloading);
    KeepAwake.release(KeepAwake.downloading);
    expect(screen.last, isTrue);

    await page.close();
    expect(screen.last, isFalse);
  });

  testWidgets('with the app hidden it goes on in the same player', (
    tester,
  ) async {
    final page = await PlayerPage.open(tester);
    page.mpv.plays(const Duration(minutes: 1));
    await page.away();
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.until(() => page.mpv.opened.length == 2);

    expect(page.players, hasLength(1));
    expect(page.mpv.opened, ['https://v.test/1', 'https://v.test/2']);
    expect(page.saved(1).isRead, isTrue);
    expect(page.searched, [1, 2]);

    await page.back();
    page.mpv.plays(const Duration(minutes: 3));
    await page.settle();
    await page.leave();
    expect(page.saved(2).lastPageRead, '180000');
    await page.close();
  });

  testWidgets("an opening is skipped by the TV's place while casting", (
    tester,
  ) async {
    final page = await PlayerPage.open(
      tester,
      settings: Settings()
        ..enableAutoSkip = true
        ..enableAniSkip = false,
    );
    SeriesPicks.of(1).skipOpening = true;
    page.mpv.plays(const Duration(minutes: 20));
    await page.settle();
    final host = tester.state(find.byType(AnimeStreamPage)) as CastHost;
    page.mpv.seeks.clear();

    host.castAt(
      const CastStatus(position: Duration(seconds: 30), playing: true),
    );
    await page.settle();

    expect(page.mpv.seeks, [const Duration(seconds: 85)]);
    await page.close();
  });

  testWidgets('a next episode that fails while casting keeps the cast', (
    tester,
  ) async {
    _airPlays(tester);
    final page = await PlayerPage.open(
      tester,
      videos: (episode) => episode.id == 2
          ? throw 'The source is down.'
          : PlayerPage.oneVideo(episode),
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    final state = tester.state(find.byType(AnimeStreamPage));
    final cast = (state as AnimeCastMixin).cast;
    unawaited(cast.startAirPlay('TV'));
    await page.settle();

    state.castNext();
    await page.until(() => page.asked.contains(2));
    await page.settle();

    expect(cast.active, isTrue);
    expect(page.players, hasLength(1));
    unawaited(cast.stop(resume: false));
    await page.settle();
    await page.close();
  });

  testWidgets('a subtitle picked for the TV is the choice for the series', (
    tester,
  ) async {
    final page = await PlayerPage.open(
      tester,
      videos: (episode) => [
        Video(
          'https://v.test/${episode.id}',
          '1080p',
          '',
          subtitles: [
            for (final name in ['English', 'Chinese'])
              vid.Track(file: 'https://v.test/$name.vtt', label: name),
          ],
        ),
      ],
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    final host = tester.state(find.byType(AnimeStreamPage)) as CastHost;
    final source = await host.castSource();
    host.castSubtitlePicked(
      source.subtitles.indexWhere((s) => s.$1 == 'Chinese'),
    );
    expect(SeriesPicks.of(1).subtitle!.title, 'Chinese');
    expect((await host.castSource()).subtitle, 1);

    host.castSubtitlePicked(null);
    expect(SeriesPicks.of(1).subtitle!.off, isTrue);
    expect((await host.castSource()).subtitle, isNull);
    await page.close();
  });

  testWidgets('N on a tablet\'s keyboard opens the next episode', (
    tester,
  ) async {
    final page = await PlayerPage.open(tester);
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await page.until(() => page.players.length == 2);
    await page.until(() => page.mpv.opened.isNotEmpty);

    expect(page.mpv.opened, ['https://v.test/2']);
    await page.close();
  });

  testWidgets('the next episode stays on the server switched to', (
    tester,
  ) async {
    final page = await PlayerPage.open(
      tester,
      videos: (episode) => [
        for (final name in ['Kwik', 'Vid'])
          Video('https://v.test/${episode.id}/$name', '$name 1080p', ''),
      ],
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    final host =
        tester.state(find.byType(AnimeStreamPage)) as AnimePlaybackFailureMixin;
    host.playServer(Video('https://v.test/1/Vid', 'Vid 1080p', ''));
    await page.settle();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await page.until(() => page.players.length == 2);
    await page.until(() => page.mpv.opened.isNotEmpty);

    expect(page.mpv.opened, ['https://v.test/2/Vid']);
    await page.close();
    expect(SeriesPicks.of(1).heldServer, isNull);
  });

  testWidgets('another server goes on where this one was, with the subtitle', (
    tester,
  ) async {
    const at = Duration(minutes: 12);
    Video server(String name) => Video(
      'https://v.test/$name.m3u8',
      '$name 1080p',
      '',
      subtitles: [vid.Track(file: 'https://v.test/en.vtt', label: 'English')],
    );
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
      videos: (_) => [server('Kwik'), server('Vid')],
    );
    page.mpv.plays(at);
    await page.settle();
    final host =
        tester.state(find.byType(AnimeStreamPage)) as AnimePlaybackFailureMixin;

    host.playServer(server('Vid'));
    await page.until(() => page.mpv.opened.length == 2);

    expect(page.mpv.opened.last, 'https://v.test/Vid.m3u8');
    expect(page.mpv.starts.last, at);
    await page.settle();
    expect(page.mpv.dropped, isEmpty);
    expect(page.mpv.state.track.subtitle.title, 'English');
    await page.close();
  });

  testWidgets('a source that fails on being asked again keeps the player', (
    tester,
  ) async {
    var answers = 0;
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
      videos: (episode) {
        if (++answers > 1) throw Exception('the source is down');
        return [
          for (final name in ['Kwik', 'Vid'])
            Video('https://v.test/${episode.id}/$name', '$name 1080p', ''),
        ];
      },
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    page.mpv.ends();
    await page.until(
      () => find.byType(PlaybackFailureCard).evaluate().isNotEmpty,
    );

    expect(find.byType(AnimeStreamPage), findsOneWidget);
    expect(find.text('Vid 1080p'), findsOneWidget);
    await page.settle();
    final asked = answers;
    await tester.tap(find.text('Retry'));
    await page.settle();
    expect(answers, greaterThan(asked));
    expect(find.byType(PlaybackFailureCard), findsOneWidget);
    await page.close();
  });

  testWidgets('the bar names its buttons, and Settings holds what is not in '
      'it', (tester) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
      videos: (episode) => [
        for (final name in ['1080p', '720p'])
          Video('https://v.test/${episode.id}/$name', name, ''),
      ],
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();

    final names = ['Skip', 'Subtitle', 'Speed', 'Settings', 'Rotate'];
    for (final name in [...names, '+85', '1×']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('Quality'), findsNothing);

    await tester.tap(find.text('+85'));
    await page.settle();
    expect(page.mpv.seeks.last, const Duration(minutes: 1, seconds: 85));
    await tester.longPress(find.text('+85'));
    await page.settle();
    expect(find.text('Skip button jumps'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await page.settle();

    expect(find.byTooltip('More'), findsNothing);
    await tester.tap(find.text('Settings'));
    await page.settle();
    for (final name in ['Quality', 'Audio', 'Fit', 'Sleep timer']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    await tester.ensureVisible(find.text('Buttons in the bar'));
    await tester.tap(find.text('Buttons in the bar'));
    await page.settle();
    expect(find.text('Names under the buttons'), findsOneWidget);
    await page.close();
  });

  testWidgets('a video plays on under the panels over its bar', (tester) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
      videos: (episode) => [
        Video(
          'https://v.test/${episode.id}',
          '1080p',
          '',
          subtitles: [
            vid.Track(file: 'https://v.test/en.vtt', label: 'English'),
          ],
        ),
      ],
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();

    await tester.tap(find.text('Speed'));
    await page.settle();
    await tester.tap(find.byTooltip('Increase'));
    await tester.pump(const Duration(seconds: 10));
    expect((page.mpv.state.rate, page.mpv.state.playing), (1.1, true));
    expect(find.text('1.1×'), findsNWidgets(2));
    await tester.tapAt(const Offset(200, 100));
    await page.settle();
    expect(find.byType(SpeedPanel), findsNothing);

    await tester.tap(find.text('Subtitle'));
    await page.settle();
    expect(find.text('Timing'), findsOneWidget);
    await tester.tap(find.text('Off').first);
    await page.settle();
    await tester.tap(find.text('Subtitle'));
    await page.settle();
    expect(find.text('Timing'), findsNothing);

    await tester.tap(find.text('English'));
    await page.settle();
    await tester.tap(find.text('Subtitle'));
    await page.settle();
    await tester.tap(find.text('Timing'));
    await page.settle();
    expect(find.text('Subtitle timing'), findsOneWidget);
    expect(page.mpv.state.playing, isTrue);
    await page.close();
  });

  testWidgets('a video plays on beside the panel of its filters, which gives '
      'the picture room', (tester) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    final whole = tester.getSize(find.byType(mkv.Video));

    await tester.tap(find.text('Settings'));
    await page.settle();
    await tester.tap(find.text('Video filters'));
    await page.settle();
    expect(find.byType(Slider).hitTestable(), findsWidgets);
    expect(page.mpv.state.playing, isTrue);
    expect(
      tester.getSize(find.byType(mkv.Video)).height,
      lessThan(whole.height),
    );
    expect(find.byType(AnimatedIcon).hitTestable(), findsNothing);

    await tester.tap(find.byTooltip('Close'));
    await page.settle();
    expect(tester.getSize(find.byType(mkv.Video)), whole);
    await page.close();
  });

  testWidgets('a video that loads says so, and after a while names the other '
      'servers', (tester) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
      videos: (episode) => [
        Video('https://v.test/${episode.id}', 'A', ''),
        Video('https://w.test/${episode.id}', 'B', ''),
      ],
    );
    page.mpv.plays(const Duration(minutes: 1));
    page.mpv.waits(true);
    Future<void> seconds(int count) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
    }

    await seconds(5);
    expect(find.text('Loading'), findsOneWidget);
    expect(find.text('Try another server'), findsNothing);
    await seconds(12);
    expect(find.text('Try another server'), findsOneWidget);

    page.mpv.waits(false);
    await page.settle();
    expect(find.text('Loading'), findsNothing);
    await page.close();
  });

  testWidgets('a swipe pulled up seeks nowhere, and a pinch fills the screen '
      'and fits again', (tester) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();

    final swipe = await tester.startGesture(const Offset(100, 300));
    await swipe.moveBy(const Offset(60, 0));
    await swipe.moveBy(const Offset(20, 0));
    await swipe.moveBy(const Offset(40, -100));
    await tester.pump();
    expect(find.text('Release to cancel'), findsOneWidget);
    await swipe.up();
    await page.settle();
    expect(page.mpv.seeks, isEmpty);

    final picture = find.descendant(
      of: find.byType(mkv.Video),
      matching: find.byType(FittedBox),
    );
    BoxFit fit() => tester.widget<FittedBox>(picture.first).fit;
    Future<void> pinch(double from, double to) async {
      final a = await tester.startGesture(Offset(196 - from, 300), pointer: 7);
      final b = await tester.startGesture(Offset(196 + from, 300), pointer: 8);
      await a.moveTo(Offset(196 - to, 300));
      await b.moveTo(Offset(196 + to, 300));
      await a.up();
      await b.up();
      await page.settle();
    }

    await pinch(30, 130);
    expect(fit(), BoxFit.cover);
    await pinch(130, 30);
    expect(fit(), BoxFit.contain);
    expect(page.mpv.seeks, isEmpty);
    await page.close();
  });

  testWidgets('the moon opens its panel, which starts a time or the end of a '
      'chapter and says when the book stops', (tester) async {
    useScreen(tester, const Size(393, 852));
    var now = DateTime(2026, 1, 1, 23);
    playerClock = () => now;
    addTearDown(() => playerClock = DateTime.now);
    final page = await PlayerPage.open(
      tester,
      settings: Settings()
        ..playerGestureHintSeen = true
        ..sleepMinutes = 45,
    );
    page.mpv.has(const Tracks(video: [], audio: [AudioTrack('1', null, null)]));
    page.mpv.plays(
      const Duration(minutes: 1),
      length: const Duration(hours: 2),
    );
    await page.settle();
    expect(find.text('45'), findsOneWidget);

    await tester.tap(find.text('Sleep'));
    await page.settle();
    expect(playerSleep.value, isNull);
    final panel = find.byType(SleepPanel);
    Finder said(String text) =>
        find.descendant(of: panel, matching: find.text(text));
    Future<void> tap(Finder what) async {
      await tester.tap(what);
      await page.settle();
    }

    final onOff = find.descendant(of: panel, matching: find.byType(Switch));
    await tap(onOff);
    expect(playerSleep.value?.length, const Duration(minutes: 45));
    for (final text in ['Time left', 'Set for', 'Stops at', '45 min']) {
      expect(said(text), findsWidgets, reason: text);
    }
    expect(said('11:45\u00a0PM'), findsOneWidget);

    await tap(said('Chapters'));
    expect(playerSleep.value?.end, isNull);
    for (final (text, there) in [('3', true), ('5', false)]) {
      expect(said(text), there ? findsOneWidget : findsNothing, reason: text);
    }
    await tap(said('1'));
    expect(playerSleep.value?.end, SleepEnd.chapter);
    expect(said('Stops after “Episode 1”'), findsOneWidget);
    expect(said('in 1 h 59 min, at 12:59\u00a0AM'), findsOneWidget);
    await tap(said('3'));
    expect(playerSleep.value?.toGo, 3);
    expect(said('Stops after “Episode 3”'), findsOneWidget);
    expect(
      find.descendant(of: panel, matching: find.textContaining('at 1')),
      findsNothing,
    );
    await tester.tapAt(const Offset(200, 100));
    await page.settle();

    await tap(find.text('Sleep'));
    expect(playerSleep.value?.chapters, 3);
    await tap(onOff);
    expect(playerSleep.value, isNull);
    await tap(onOff);
    expect(playerSleep.value?.chapters, 3);
    await tap(said('Time'));
    await tap(find.descendant(of: panel, matching: find.byTooltip('Increase')));
    expect(playerSleep.value?.length, const Duration(minutes: 50));
    playerSleep.set(null);
    await tap(find.descendant(of: panel, matching: find.byTooltip('Decrease')));
    expect(playerSleep.value?.length, const Duration(minutes: 45));
    final line = find.descendant(of: panel, matching: find.byType(Slider));
    final box = tester.getRect(line).deflate(13);
    await tester.tapAt(box.centerRight - const Offset(20, 0));
    await page.settle();
    expect(playerSleep.value?.length, const Duration(minutes: 45));
    final slider = tester.widget<Slider>(line);
    final moon = Offset(
      box.left + box.width * slider.value / slider.max,
      box.center.dy,
    );
    await tester.dragFrom(moon + const Offset(10, 10), const Offset(-80, 0));
    await page.settle();
    expect(playerSleep.value?.length, lessThan(const Duration(minutes: 45)));
    playerSleep.set(const Sleep.after(Duration(minutes: 45)));
    await page.settle();
    await tester.tapAt(const Offset(200, 100));
    await page.settle();

    page.mpv.plays(const Duration(minutes: 46));
    await tester.pump(const Duration(minutes: 45));
    expect((page.mpv.state.playing, playerSleep.value), (false, null));
    final slept = SeriesPicks.of(1).slept!;
    expect((slept.file, slept.at), (1, const Duration(minutes: 1)));
    now = now.add(const Duration(minutes: 1));
    await page.mpv.play();
    await tester.pump();
    expect(playerSleep.value?.length, const Duration(minutes: 45));
    expect(SeriesPicks.of(1).slept, isNull);
    await tester.pump(const Duration(seconds: 11));
    await page.close();
  });

  testWidgets('a file named as sound opens as sound, and nothing turns', (
    tester,
  ) async {
    final asked = _orientations(tester);
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      picture: false,
      settings: Settings()..fullScreenPlayer = true,
      videos: (episode) => [
        Video('https://v.test/${episode.id}.mp3?sig=1', '1080p', ''),
      ],
    );
    expect(find.byType(SoundPage), findsOneWidget);
    expect(asked.where((o) => o.length == 2), isEmpty, reason: '$asked');
    expect(find.byType(GestureHintOverlay), findsNothing);
    await page.close();
  });

  testWidgets('a file nothing tells of waits, neither as video nor as sound, '
      'and the next one opens as the last was', (tester) async {
    final asked = _orientations(tester);
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      picture: false,
      settings: Settings()..fullScreenPlayer = true,
      videos: (episode) => [
        for (final server in ['One', 'Two'])
          Video('https://v.test/$server/${episode.id}', server, ''),
      ],
    );
    expect(find.byType(PlayerWaiting), findsOneWidget);
    expect(find.byType(SoundPage), findsNothing);
    expect(find.text('Speed'), findsNothing);
    for (var i = 0; i < loadingStuckAfter.inSeconds + 2; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.byType(PlayerWaiting), findsOneWidget);
    expect(find.text('Try another server'), findsOneWidget);
    expect(find.text('Speed'), findsNothing);
    expect(asked, isEmpty);

    page.mpv.has(soundTracks);
    await page.settle();
    expect(find.byType(SoundPage), findsOneWidget);
    expect(find.byType(PlayerWaiting), findsNothing);
    expect(asked.where((o) => o.length == 2), isEmpty, reason: '$asked');
    await page.leave(paused: true);

    unawaited(page.router.push('/animePlayerView', extra: 2));
    await page.until(() => page.players.length == 2);
    expect(find.byType(SoundPage), findsOneWidget);
    await page.close();
  });

  List<Video> mp3(Chapter episode) => [
    Video('https://v.test/${episode.id}.mp3', 'mp3', ''),
  ];

  testWidgets('a title known for sound opens on its page, which stays as it is '
      'when the player comes', (tester) async {
    useScreen(tester, const Size(393, 852));
    await tester.runAsync(loadShotFonts);
    final page = await PlayerPage.open(
      tester,
      videos: mp3,
      picture: false,
      seed: () => isar.chapters.putSync(
        isar.chapters.getSync(2)!
          ..lastPageRead = '600000'
          ..duration = '1440000',
      ),
    );
    page.mpv.has(soundTracks);
    await page.leave(paused: true);

    final answer = page.holdVideos();
    unawaited(page.router.push('/animePlayerView', extra: 2));
    await page.settle();
    expect(find.byType(SoundPageOpening), findsOneWidget);
    expect(find.byType(PlayerBuffering), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    expect(find.textContaining('14 min left'), findsOneWidget);
    List<Rect> places() => [
      tester.getRect(find.byType(BackButtonIcon)),
      tester.getRect(find.text('Episode 2')),
      tester.getRect(find.byType(Slider)),
    ];
    final before = places();

    filesComing.value = {2: (path: 'Books/Part 2.mp3', size: null)};
    await tester.pump();
    expect(find.textContaining('Part 2.mp3'), findsOneWidget);
    expect(places(), before);
    filesComing.value = const {};

    answer();
    await page.until(() => page.players.length == 2);
    await page.settle();
    expect(find.byType(SoundPageOpening), findsNothing);
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    expect(places(), before);
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    expect(find.textContaining('23 min left'), findsOneWidget);
    expect(places(), before);
    await page.close();
  });

  testWidgets('before a locked episode it stops and says why, and the list '
      'leads nowhere there', (tester) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      videos: mp3,
      picture: false,
      settings: Settings()..playerGestureHintSeen = true,
      seed: () => isar.chapters.putSync(
        isar.chapters.getSync(2)!..locked = ChapterLock.purchase,
      ),
    );
    page.mpv.has(const Tracks(video: [], audio: [AudioTrack('1', null, null)]));
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    await tester.tap(find.text('Chapters'));
    await page.settle();
    Finder row(String name) => find.widgetWithText(SettingsOptionRow, name);
    final locked = row('Episode 2');
    expect(
      find.descendant(of: locked, matching: find.byType(LockMark)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: locked, matching: find.text('Buy separately')),
      findsOneWidget,
    );
    await tester.tap(locked, warnIfMissed: false);
    await page.settle();
    expect(row('Episode 3'), findsOneWidget);
    expect(page.asked, [1]);
    await tester.tapAt(const Offset(200, 20));
    await page.settle();

    page.mpv.ends();
    await page.until(
      () => find.text('The next episode is locked').evaluate().isNotEmpty,
    );
    expect(find.text('Episode 2 · Buy separately'), findsOneWidget);
    expect(page.asked, [1]);
    expect(page.mpv.opened, hasLength(1));
    expect(page.saved(1).isRead, isTrue);
    await page.close();
  });

  testWidgets("a book's next file opens in the same player, at its beginning "
      'where it went on by itself', (tester) async {
    final page = await PlayerPage.open(
      tester,
      videos: mp3,
      picture: false,
      seed: () => isar.chapters.putSync(
        isar.chapters.getSync(2)!..lastPageRead = '600000',
      ),
    );
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.until(() => page.mpv.opened.length == 2);

    expect(page.players, hasLength(1));
    expect(page.mpv.opened.last, 'https://v.test/2.mp3');
    expect(page.mpv.state.position, Duration.zero);
    expect(page.mpv.starts.last, isNull);
    expect(find.byType(SoundPage), findsOneWidget);

    page.mpv.plays(const Duration(minutes: 2));
    await page.settle();
    final mpv =
        tester.state(find.byType(AnimeStreamPage)) as AnimeMpvBridgeMixin;
    await tester.tap(find.byIcon(Symbols.skip_previous_rounded));
    await page.until(() => page.mpv.opened.length == 3);
    expect(page.players, hasLength(1));
    expect(mpv.mpvBridgePlayer.state.playing, isTrue);
    await page.close();
  });

  testWidgets('Play after a file that ended and stayed goes on to the next', (
    tester,
  ) async {
    final page = await PlayerPage.open(
      tester,
      videos: mp3,
      picture: false,
      settings: Settings()..autoPlayNextFile = false,
    );
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.settle();
    expect(page.mpv.opened, hasLength(1));

    final mpv =
        tester.state(find.byType(AnimeStreamPage)) as AnimeMpvBridgeMixin;
    await mpv.mpvBridgePlayer.playOrPause();
    await page.until(() => page.mpv.opened.length == 2);
    expect(page.mpv.opened.last, 'https://v.test/2.mp3');
    expect(page.saved(1).isRead, isTrue);
    await page.close();
  });

  testWidgets('Play asks again for a next episode that did not come', (
    tester,
  ) async {
    var there = false;
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
      videos: (episode) => episode.id == 1 || there
          ? [Video('https://v.test/${episode.id}', 'one', '')]
          : const [],
    );
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.until(() => page.asked.contains(2));
    await tester.pump(const Duration(seconds: 1));
    expect(page.players, hasLength(1));

    there = true;
    final mpv =
        tester.state(find.byType(AnimeStreamPage)) as AnimeMpvBridgeMixin;
    await mpv.mpvBridgePlayer.playOrPause();
    await page.until(() => page.players.length == 2);
    expect(page.players.first.opened, hasLength(1));
    expect(page.mpv.opened, ['https://v.test/2']);
    await page.close();
  });

  testWidgets('Next pressed just before a file ends still goes on', (
    tester,
  ) async {
    final page = await PlayerPage.open(
      tester,
      videos: mp3,
      picture: false,
      settings: Settings()..autoPlayNextFile = false,
    );
    page.mpv.plays(const Duration(minutes: 24));
    await page.away();
    final answer = page.holdVideos();
    final state = tester.state(find.byType(AnimeStreamPage));
    (state as AnimeEpisodeMixin).playNextEpisode();
    await page.settle();
    expect(page.asked, contains(2));
    page.mpv.ends();
    await page.settle();
    answer();
    await page.until(() => page.mpv.opened.length == 2);
    expect(page.mpv.opened.last, 'https://v.test/2.mp3');
    await page.back();
    await page.close();
  });

  testWidgets(
    'a next file called off while casting leaves the TV its buttons',
    (tester) async {
      _airPlays(tester);
      final page = await PlayerPage.open(tester, videos: mp3, picture: false);
      page.mpv.plays(const Duration(minutes: 1));
      await page.settle();
      final state = tester.state(find.byType(AnimeStreamPage));
      final cast = (state as AnimeCastMixin).cast;
      unawaited(cast.startAirPlay('TV'));
      await page.settle();
      expect(cast.between, isFalse);

      final answer = page.holdVideos();
      state.castNext();
      await page.settle();
      expect(cast.between, isTrue);
      expect((state as AnimeEpisodeMixin).stopFetching(), isTrue);
      answer();
      await page.settle();
      expect((cast.active, cast.between), (true, false));
      unawaited(cast.stop(resume: false));
      await page.settle();
      await page.close();
    },
  );

  testWidgets('a torrent opened again after ten seconds stays where the viewer '
      'is, and paused', (tester) async {
    final page = await PlayerPage.open(tester, torrents: {1});
    page.mpv.plays(const Duration(minutes: 5));
    unawaited(page.mpv.pause());
    await page.settle();
    await page.until(() => page.mpv.opened.length == 2);
    expect(page.mpv.starts, [null, const Duration(minutes: 5)]);
    expect(page.mpv.state.playing, isFalse);
    await page.close();
  });

  testWidgets('a torrent that is next while casting opens on its own page, and '
      'is not asked for over and over', (tester) async {
    _airPlays(tester);
    final page = await PlayerPage.open(tester, torrents: {2});
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    final state = tester.state(find.byType(AnimeStreamPage));
    unawaited((state as AnimeCastMixin).cast.startAirPlay('TV'));
    await page.settle();
    state.castNext();
    await page.until(() => page.players.length == 2);
    await page.settle();
    expect(page.asked.where((id) => id == 2).length, lessThanOrEqualTo(3));
    await tester.pump(const Duration(seconds: 10));
    await page.close();
  });

  testWidgets('a file of sound keeps the clock and battery, also after a '
      'double tap; a video hides them', (tester) async {
    useScreen(tester, const Size(393, 852));
    bool? shown;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIOverlays') {
          shown = (call.arguments as List).isNotEmpty;
        } else if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          shown = false;
        }
        return null;
      },
    );
    final page = await PlayerPage.open(
      tester,
      picture: false,
      settings: Settings()
        ..playerGestureHintSeen = true
        ..useLibass = false,
    );
    expect(shown, isFalse);
    page.mpv.has(const Tracks(video: [], audio: [AudioTrack('1', null, null)]));
    page.mpv.plays(const Duration(minutes: 5));
    await page.settle();
    expect(shown, isTrue);
    expect(
      tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find
                .ancestor(
                  of: find.byType(Slider),
                  matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
                )
                .first,
          )
          .value,
      SystemUiOverlayStyle.light,
    );

    const left = Offset(20, 250);
    await tester.tapAt(left);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(left);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 2));
    await page.settle();
    expect(page.mpv.seeks, isNotEmpty);
    expect(shown, isTrue);
    await tester.pump(const Duration(seconds: 10));
    await page.close();
  });

  testWidgets("a book goes on by itself while videos' autoplay is off, and "
      'its settings switch its own', (tester) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      videos: mp3,
      picture: false,
      settings: Settings()
        ..playerGestureHintSeen = true
        ..autoPlayNextEpisode = false,
    );
    page.mpv.has(const Tracks(video: [], audio: [AudioTrack('1', null, null)]));
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.until(() => page.mpv.opened.length == 2);

    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    await tester.tap(find.text('Settings'));
    await page.settle();
    await tester.tap(find.text('Play the next file automatically'));
    await page.settle();
    final settings = isar.settings.getSync(227)!;
    expect(
      (settings.autoPlayNextFile, settings.autoPlayNextEpisode),
      (false, false),
    );
    await page.close();
  });

  testWidgets('after two files the sleep timer stops the book, which goes on '
      'until then without playing the next one by itself', (tester) async {
    var there = false;
    final page = await PlayerPage.open(
      tester,
      videos: (episode) =>
          episode.id == 2 && !there ? throw 'Not there yet' : mp3(episode),
      picture: false,
      settings: Settings()..autoPlayNextFile = false,
    );
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    playerSleep.set(const Sleep.at(SleepEnd.chapter, chapters: 2));
    page.mpv.ends();
    await page.until(() => find.text('Retry').evaluate().isNotEmpty);
    expect(playerSleep.value?.toGo, 2, reason: 'the next one is not there');

    there = true;
    await tester.tap(find.text('Retry'));
    await page.until(() => page.mpv.opened.length == 2);
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    expect(playerSleep.value?.toGo, 1);
    page.mpv.ends();
    await page.settle();
    expect((playerSleep.value, page.mpv.opened.length), (null, 2));
    expect(page.mpv.state.playing, isFalse);
    await page.close();
  });

  testWidgets('an episode picked while its videos are slow opens, though the '
      'one playing ends first', (tester) async {
    final page = await PlayerPage.open(tester, episodes: 4);
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    final state =
        tester.state(find.byType(AnimeStreamPage)) as AnimeEpisodeMixin;
    final answer = page.holdVideos();
    state.goToEpisode(isar.chapters.getSync(4)!);
    await page.settle();
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.settle();
    expect(page.players, hasLength(1));
    answer();
    await page.until(() => page.players.length == 2);
    await page.until(() => page.mpv.opened.isNotEmpty);
    expect(page.mpv.opened, ['https://v.test/4']);
    await page.close();
  });

  testWidgets('of three episodes to go the ones left behind count, each in a '
      'page of its own', (tester) async {
    final page = await PlayerPage.open(
      tester,
      episodes: 5,
      episode: 2,
      settings: Settings()..autoPlayNextEpisode = false,
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    playerSleep.set(const Sleep.at(SleepEnd.chapter, chapters: 3));
    AnimeEpisodeMixin state() =>
        tester.state(find.byType(AnimeStreamPage).last) as AnimeEpisodeMixin;
    Future<void> comes(int pages) async {
      await page.until(() => page.players.length == pages);
      page.mpv.has(videoTracks);
      page.mpv.plays(const Duration(minutes: 1));
      await page.settle();
    }

    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await comes(2);
    expect((state().episode.id, playerSleep.value?.toGo), (3, 2));
    state().playPreviousEpisode();
    await comes(3);
    expect((state().episode.id, playerSleep.value?.toGo), (2, 3));
    state().goToEpisode(isar.chapters.getSync(4)!);
    await comes(4);
    expect((state().episode.id, playerSleep.value?.toGo), (4, 1));
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.settle();
    expect((playerSleep.value, page.players.length), (null, 4));
    await page.close();
  });

  testWidgets('an episode listed twice, as sub and as dub, counts once', (
    tester,
  ) async {
    final page = await PlayerPage.open(
      tester,
      episodes: 4,
      seed: () {
        for (var i = 1; i <= 4; i++) {
          final sub = isar.chapters.getSync(i)!..scanlator = 'Sub';
          isar.chapters.putSync(sub);
          final dub = Chapter(id: 10 + i, mangaId: 1, name: sub.name)
            ..url = '/dub/$i'
            ..scanlator = 'Dub'
            ..manga.value = isar.mangas.getSync(1);
          isar.chapters.putSync(dub);
          dub.manga.saveSync();
        }
      },
    );
    AnimeSleepMixin state() =>
        tester.state(find.byType(AnimeStreamPage).last) as AnimeSleepMixin;
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    expect([for (final s in state().sleepStops()) s.chapters], [1, 2, 3]);
    playerSleep.set(const Sleep.at(SleepEnd.chapter, chapters: 3));
    expect(state().sleepStopsAfter(), contains('Episode 3'));

    Future<void> goTo(int episode, {required int pages}) async {
      (state() as AnimeEpisodeMixin).goToEpisode(
        isar.chapters.getSync(episode)!,
      );
      await page.until(() => page.players.length == pages);
      page.mpv.has(videoTracks);
      page.mpv.plays(const Duration(minutes: 1));
      await page.settle();
    }

    await goTo(2, pages: 2);
    expect(playerSleep.value?.toGo, 2);
    await goTo(12, pages: 3);
    expect(playerSleep.value?.toGo, 2, reason: 'the same one, dubbed');
    await goTo(1, pages: 4);
    expect(playerSleep.value?.toGo, 3);
    await page.close();
  });

  testWidgets('chapters inside the file count, and are named, timed and marked '
      'where it stops', (tester) async {
    final page = await PlayerPage.open(tester, videos: mp3, picture: false);
    page.mpv.has(const Tracks(video: [], audio: [AudioTrack('1', null, null)]));
    page.mpv.plays(const Duration(seconds: 58));
    await page.settle();
    final state = tester.state(find.byType(AnimeStreamPage)) as AnimeSleepMixin;
    state.fileChapters.marks.value = _inside;
    page.mpv.plays(const Duration(seconds: 59));
    await page.settle();
    expect(
      [for (final s in state.sleepStops()) (s.end, s.chapters, s.name)],
      const [
        (SleepEnd.chapter, 1, null),
        (SleepEnd.chapter, 2, null),
        (SleepEnd.chapter, 3, null),
        (SleepEnd.chapter, 5, null),
        (SleepEnd.file, 1, 'File'),
      ],
    );
    state.setSleep(const Sleep.at(SleepEnd.chapter, chapters: 5));
    expect(state.sleepStopsAfter(), 'Episode 2');
    expect((state.sleepMark(), state.sleepPlace?.file), (null, 2));

    state.setSleep(const Sleep.at(SleepEnd.chapter, chapters: 2));
    expect(state.sleepStopsAfter(), 'Two');
    expect(playerSleep.value?.left, const Duration(seconds: 121));
    expect(state.sleepMark(), const Duration(seconds: 180));

    page.mpv.plays(const Duration(seconds: 200));
    await page.settle();
    state.setSleep(const Sleep.at(SleepEnd.chapter, chapters: 2));
    final episode = state as AnimeEpisodeMixin;
    unawaited(
      episode.openMedia(
        episode.video.value!,
        from: const Duration(seconds: 200),
      ),
    );
    await page.settle();
    page.mpv.plays(const Duration(seconds: 1));
    await page.settle();
    expect(page.mpv.seeks, const [Duration(seconds: 200)]);
    page.mpv.plays(const Duration(seconds: 201));
    await page.settle();
    expect(playerSleep.value?.toGo, 2);

    page.mpv.plays(const Duration(seconds: 59));
    await page.settle();
    state.setSleep(const Sleep.at(SleepEnd.chapter, chapters: 2));
    page.mpv.plays(const Duration(seconds: 61));
    await page.settle();
    expect(playerSleep.value?.toGo, 1);
    expect(page.mpv.state.playing, isTrue);
    page.mpv.plays(const Duration(seconds: 179));
    await page.settle();
    page.mpv.plays(const Duration(seconds: 181));
    await page.settle();
    expect((playerSleep.value, page.mpv.state.playing), (null, false));
    await page.close();
  });

  testWidgets('a next file that does not come is said, on the lock screen '
      'too, and the book stays where it ended', (tester) async {
    var there = false;
    final page = await PlayerPage.open(
      tester,
      picture: false,
      videos: (episode) => episode.id == 2 && !there
          ? throw 'The file is not in “Books”.'
          : mp3(episode),
    );
    final shown = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.kodjodevf.mangayomi.now_playing'),
      (call) async {
        if (call.method == 'update') {
          shown.add((call.arguments as Map)['title']);
        }
        return null;
      },
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.away();
    await tester.pump(const Duration(seconds: 2));
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.until(() => shown.lastOrNull == 'The file is not in “Books”.');

    expect(page.mpv.opened, ['https://v.test/1.mp3']);
    await page.back();
    expect(find.text('The file is not in “Books”.'), findsOneWidget);
    expect(page.players, hasLength(1));

    there = true;
    final mpv =
        tester.state(find.byType(AnimeStreamPage)) as AnimeMpvBridgeMixin;
    await mpv.mpvBridgePlayer.playOrPause();
    await page.until(() => page.mpv.opened.length == 2);
    expect(page.mpv.opened.last, 'https://v.test/2.mp3');
    expect(find.text('The file is not in “Books”.'), findsNothing);
    await page.close();
  });

  testWidgets('a next episode that failed ahead of time is asked for again', (
    tester,
  ) async {
    var asks = 0;
    final page = await PlayerPage.open(
      tester,
      videos: (episode) => episode.id == 2 && ++asks == 1
          ? throw 'HTTP 502'
          : PlayerPage.oneVideo(episode),
    );
    page.mpv.plays(const Duration(minutes: 22));
    await page.until(() => asks == 1);
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.until(() => page.players.length == 2);
    await page.until(() => page.mpv.opened.isNotEmpty);
    expect(page.mpv.opened, ['https://v.test/2']);
    await page.close();
  });

  testWidgets('a next file asked for without a network comes with it', (
    tester,
  ) async {
    var online = false;
    final page = await PlayerPage.open(
      tester,
      picture: false,
      videos: (episode) => episode.id == 2 && !online
          ? throw 'ClientException: Failed host lookup'
          : mp3(episode),
    );
    page.connections = const ['none'];
    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.until(() => find.text('No internet').evaluate().isNotEmpty);
    expect(page.mpv.opened, hasLength(1));

    online = true;
    await page.connect();
    await page.until(() => page.mpv.opened.length == 2);
    expect(page.mpv.opened.last, 'https://v.test/2.mp3');
    await page.close();
  });

  testWidgets("the name at the top leads to the title's page, and leaves the "
      'player', (tester) async {
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    await tester.tap(find.byType(PlayerTitle));
    await page.until(() => find.text('Page of 1').evaluate().isNotEmpty);
    await page.settle();
    expect(find.byType(AnimeStreamPage), findsNothing);
    expect(page.saved(1).lastPageRead, '60000');
    await page.close();
  });

  testWidgets('a file of sound has a page of its own, which stays', (
    tester,
  ) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..playerGestureHintSeen = true,
    );
    final spoken = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.kodjodevf.mangayomi.now_playing'),
      (call) async {
        if (call.method == 'update') {
          spoken.add((call.arguments as Map)['sound']);
        }
        return null;
      },
    );
    page.mpv.has(const Tracks(video: [], audio: [AudioTrack('1', null, null)]));
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    await tester.pump(const Duration(seconds: 10));
    expect(spoken.last, isTrue);

    expect(find.byType(SoundPage), findsOneWidget);
    for (final name in ['Chapters', 'Speed', 'Sleep', 'Lock', 'Settings']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('Subtitle'), findsNothing);
    page.mpv.reads('The wind rose.');
    await tester.pump();
    await tester.pump();
    expect(find.text('The wind rose.'), findsNothing);
    for (final time in ['1:00', '23 min left in this file', '−23:00']) {
      expect(find.text(time), findsOneWidget, reason: time);
    }
    await tester.tap(find.text('Speed'));
    await page.settle();
    expect(page.mpv.state.playing, isTrue);
    final panel = find.byType(SpeedPanel);
    Slider slider() => tester.widget<Slider>(
      find.descendant(of: panel, matching: find.byType(Slider)),
    );
    expect((slider().min, slider().max), (0.5, 3));
    slider().onChanged!(1.6500001);
    slider().onChangeEnd!(1.6500001);
    await page.settle();
    expect(page.mpv.state.rate, 1.7);
    await tester.tap(find.byTooltip('Reset: 1×'));
    await page.settle();
    expect(page.mpv.state.rate, 1);
    await tester.tap(find.byTooltip('Speed slider'));
    await page.settle();
    await tester.tap(find.byTooltip('Step: Increase'));
    await tester.tap(find.byTooltip('Fastest: Increase'));
    await tester.pump();
    await tester.tap(find.byTooltip('Back').last);
    await page.settle();
    expect(slider().max, 3.5);
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byTooltip('Increase'));
      await tester.pump();
    }
    await page.settle();
    expect(page.mpv.state.rate, 2);
    expect(find.text('12 min left in this file'), findsOneWidget);
    await tester.tapAt(const Offset(200, 100));
    await page.settle();

    final finger = await tester.startGesture(const Offset(200, 250));
    await tester.pump(const Duration(seconds: 1));
    expect(page.mpv.state.rate, 4);
    expect(find.text('4×'), findsOneWidget);
    expect(find.byType(TemporaryPlaybackSpeedSelector), findsNothing);
    expect(find.text('12 min left in this file'), findsOneWidget);
    await finger.up();
    await page.settle();
    expect(page.mpv.state.rate, 2);
    expect(find.text('2×'), findsOneWidget);
    await tester.tap(find.text('Settings'));
    await page.settle();
    for (final name in [
      'Speed',
      'Sleep',
      'Lock',
      'Back and forward',
      'Openings and endings',
      'Play the next file automatically',
      'Buttons in the bar',
    ]) {
      expect(find.text(name), findsWidgets, reason: name);
    }
    for (final name in ['Fit', 'Video filters', 'Subtitle', 'More settings']) {
      expect(find.text(name), findsNothing, reason: name);
    }
    page.router.pop();
    await page.settle();

    await tester.tap(find.text('Chapters'));
    await page.settle();
    expect(find.byType(BookChapters), findsOneWidget);
    expect(find.text('Episode 2'), findsOneWidget);
    await tester.tap(find.text('Episode 2'));
    await page.until(() => page.mpv.opened.length == 2);
    expect(page.players, hasLength(1));
    page.mpv.has(const Tracks(video: [], audio: [AudioTrack('1', null, null)]));
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    await tester.pump(const Duration(seconds: 10));

    expect(find.bySemanticsLabel('Hide controls'), findsNothing);

    final mpv =
        tester.state(find.byType(AnimeStreamPage)) as AnimeMpvBridgeMixin;
    mpv.mpvChapterMarks.value = const [('Harbor', 0), ('Open Sea', 75000)];
    mpv.mpvCurrentChapterMark.value = 0;
    await tester.pump();
    expect(find.text('−0:15'), findsOneWidget);
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    await drag.moveBy(const Offset(20, 0));
    page.mpv.plays(const Duration(seconds: 76));
    await tester.pump();
    await drag.up();
    await tester.pump();
    expect(page.mpv.seeks.last, lessThan(const Duration(seconds: 75)));

    unawaited(page.mpv.pause());
    await page.settle();
    await tester.tap(find.text('Chapters'));
    await page.settle();
    await tester.tap(
      find.descendant(
        of: find.byType(BookChapters),
        matching: find.text('Open Sea'),
      ),
    );
    await page.settle();
    expect(page.mpv.seeks.last, const Duration(seconds: 75));
    expect(page.mpv.state.playing, isTrue);
    mpv.mpvCurrentChapterMark.value = 0;
    await page.settle();

    await tester.tap(find.text('Lock'));
    await page.settle();
    final padlock = find.byKey(const ValueKey('player-lock'));
    expect(padlock, findsNothing);
    expect(find.text('Speed').hitTestable(), findsNothing);
    expect(find.bySemanticsLabel('Speed'), findsNothing);
    await tester.tap(find.text('Harbor'), warnIfMissed: false);
    await page.settle();
    expect(find.text('Open Sea'), findsNothing);
    await tester.tap(padlock);
    await page.settle();
    expect(find.text('Speed').hitTestable(), findsOneWidget);
    expect(padlock, findsNothing);
    await page.close();
  });

  testWidgets('a long book lists only the rows in sight, with the file '
      'playing among them', (tester) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      episodes: 500,
      episode: 250,
      videos: mp3,
      picture: false,
      settings: Settings()..playerGestureHintSeen = true,
    );
    page.mpv.has(const Tracks(video: [], audio: [AudioTrack('1', null, null)]));
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    await tester.tap(find.text('Chapters'));
    await page.settle();

    expect(find.byType(SettingsOptionRow).evaluate().length, lessThan(40));
    final playing = find.widgetWithText(SettingsOptionRow, 'Episode 250');
    expect(playing.hitTestable(), findsOneWidget);
    final list = tester.getRect(find.byType(CustomScrollView));
    final at = (tester.getTopLeft(playing).dy - list.top) / list.height;
    expect(at, inInclusiveRange(0.2, 0.45));

    bool marked(String range) => tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, range))
        .selected;
    expect((marked('201–300'), marked('101–200')), (true, false));
    await tester.tap(find.widgetWithText(ChoiceChip, '301–400'));
    await page.settle();
    expect(find.text('Episode 301').hitTestable(), findsOneWidget);
    await page.close();
  });

  testWidgets("a book's list shows what was heard, and what is left of the "
      'file heard in part', (tester) async {
    useScreen(tester, const Size(393, 852));
    final page = await PlayerPage.open(
      tester,
      episodes: 5,
      episode: 3,
      videos: mp3,
      picture: false,
      settings: Settings()..playerGestureHintSeen = true,
      seed: () {
        isar.chapters.putSync(isar.chapters.getSync(1)!..isRead = true);
        isar.chapters.putSync(
          isar.chapters.getSync(2)!
            ..duration = '1800000'
            ..lastPageRead = '1080000',
        );
        isar.chapters.putSync(isar.chapters.getSync(4)!..duration = '1800000');
      },
    );
    page.mpv.has(const Tracks(video: [], audio: [AudioTrack('1', null, null)]));
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    await tester.tap(find.text('Chapters'));
    await page.settle();

    SettingsOptionRow row(int episode) => tester.widget(
      find.widgetWithText(SettingsOptionRow, 'Episode $episode'),
    );
    expect((row(1).faint, row(1).detail), (true, null));
    expect((row(2).faint, row(2).detail), (false, '12 min left'));
    expect(row(2).hint, '30:00');
    expect((row(3).faint, row(3).selected), (false, true));

    page.router.pop();
    await page.settle();
    playerSleep.set(const Sleep.after(Duration(minutes: 45)));
    await tester.tap(find.text('Chapters'));
    await page.settle();
    expect(
      [for (var i = 1; i <= 5; i++) row(i).moon],
      [for (var i = 1; i <= 5; i++) i == 4],
    );

    page.mpv.plays(const Duration(minutes: 24));
    await page.settle();
    page.mpv.ends();
    await page.until(() => page.mpv.opened.length == 2);
    page.mpv.plays(const Duration(seconds: 5));
    await page.settle();
    expect((row(3).faint, row(3).selected), (true, false));
    expect((row(4).faint, row(4).selected), (false, true));
    await page.close();
  });

  for (final (after, speed, left) in [
    ('1800000', 1.0, '53 min left in the book'),
    ('1800000', 2.0, '27 min left in the book'),
    (null, 2.0, '12 min left in this file'),
  ]) {
    testWidgets('a book in several files says $left', (tester) async {
      useScreen(tester, const Size(393, 852));
      final page = await PlayerPage.open(
        tester,
        episode: 2,
        settings: Settings()
          ..playerGestureHintSeen = true
          ..defaultPlayBackSpeed = speed,
        seed: () {
          final book = isar.mangas.getSync(1)!..isLocalArchive = true;
          isar.mangas.putSync(book);
          final last = isar.chapters.getSync(3)!..duration = after;
          isar.chapters.putSync(last);
        },
      );
      page.mpv.has(
        const Tracks(video: [], audio: [AudioTrack('1', null, null)]),
      );
      page.mpv.plays(const Duration(minutes: 1));
      await page.settle();
      expect(find.text(left), findsOneWidget);
      await page.close();
    });
  }

  testWidgets('comments are faint while the buttons show', (tester) async {
    final page = await PlayerPage.open(tester);
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    double opacity() => tester
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.byType(DanmakuLayer),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(opacity(), lessThan(1));

    await tester.pump(const Duration(seconds: 10));
    await page.settle();
    expect(opacity(), 1);
    await page.close();
  });

  testWidgets("Android's small window has no comments", (tester) async {
    final page = await PlayerPage.open(tester);
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    Future<void> say(mkv.PipEvent event) async {
      tester.widget<mkv.Video>(find.byType(mkv.Video)).onPipEvent!(event);
      await tester.pump();
    }

    await say(const mkv.PipDidStart());
    expect(find.byType(DanmakuLayer), findsOneWidget);
    await say(const mkv.PipDidStop());

    debugPlatformOverride = TargetPlatform.android;
    await say(const mkv.PipDidStart());
    expect(find.byType(DanmakuLayer), findsNothing);
    await say(const mkv.PipDidStop());
    expect(find.byType(DanmakuLayer), findsOneWidget);
    await page.close();
  });

  testWidgets('the small window jumps as far as set', (tester) async {
    final page = await PlayerPage.open(
      tester,
      settings: Settings()..defaultDoubleTapToSkipLength = 5,
    );

    expect(
      tester.widget<mkv.Video>(find.byType(mkv.Video)).pip!.skip,
      const Duration(seconds: 5),
    );
    await page.close();
  });

  testWidgets('on a TV leaving the app starts no picture-in-picture', (
    tester,
  ) async {
    debugIsTvOverride = true;
    addTearDown(() => debugIsTvOverride = null);
    final page = await PlayerPage.open(tester);

    expect(
      tester.widget<mkv.Video>(find.byType(mkv.Video)).pip!.autoEnter,
      isFalse,
    );
    await page.close();
  });

  testWidgets("the TV's buttons stay under a screen reader", (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    debugIsTvOverride = true;
    addTearDown(() => debugIsTvOverride = null);
    final page = await PlayerPage.open(tester);
    page.mpv.plays(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 30));
    await page.settle();

    expect(find.byIcon(Symbols.replay_rounded), findsOneWidget);
    await page.close();
  });

  testWidgets("an episode opens with the subtitle file added to it", (
    tester,
  ) async {
    final page = await PlayerPage.open(tester);
    await tester.runAsync(
      () => SeriesPicks.of(1).keepSubtitle(
        1,
        '1'.codeUnits,
        SubtitleTrack.uri('mine.ass', title: 'mine.ass'),
      ),
    );
    await page.leave();
    unawaited(page.router.push('/animePlayerView', extra: 1));
    await page.until(() => page.players.length == 2);
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();

    expect(page.mpv.state.track.subtitle.id, matches(r'1-\w+\.ass$'));

    const listed = SubtitleTrack('2', 'mine.ass', 'auto');
    page.mpv.has(const Tracks(subtitle: [listed]));
    final host =
        tester.state(find.byType(AnimeStreamPage)) as AnimeTrackSelectionMixin;
    await host.pickSubtitleTrack(listed);
    expect(SeriesPicks.of(1).addedSubtitle(1), isNotNull);
    await page.close();
  });
}
