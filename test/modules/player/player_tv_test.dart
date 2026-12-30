import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/player/widgets/playback_failure_card.dart';
import 'package:mangayomi/modules/player/widgets/tv_player_settings_panel.dart';
import 'package:mangayomi/modules/player/widgets/up_next_card.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shiori/shiori.dart';

import '../../support/player_page.dart';

void main() {
  setUp(() => debugIsTvOverride = true);
  tearDown(() => debugIsTvOverride = null);

  bool remoteIn(WidgetTester tester, Type card) {
    final at = FocusManager.instance.primaryFocus?.context;
    return at != null &&
        find
            .ancestor(
              of: find.byElementPredicate((e) => e == at),
              matching: find.byType(card),
            )
            .evaluate()
            .isNotEmpty;
  }

  testWidgets('the remote goes to the next episode once the controls hide, and '
      'back to them with an arrow', (tester) async {
    final page = await PlayerPage.open(
      tester,
      platform: TargetPlatform.android,
      settings: Settings()..autoPlayNextEpisode = true,
    );
    page.mpv.plays(const Duration(minutes: 23, seconds: 45));
    await page.settle();
    expect(find.byType(UpNextCard), findsOneWidget);
    expect(remoteIn(tester, UpNextCard), isFalse, reason: 'controls show');

    await tester.pump(const Duration(seconds: 5));
    await page.settle();
    expect(remoteIn(tester, UpNextCard), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await page.settle();
    expect(remoteIn(tester, UpNextCard), isFalse);

    await tester.pump(const Duration(seconds: 5));
    await page.settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await page.until(() => page.asked.contains(2));
    await page.close();
  });

  testWidgets('an offer that comes leaves the remote to the open settings', (
    tester,
  ) async {
    final page = await PlayerPage.open(
      tester,
      platform: TargetPlatform.android,
      settings: Settings()..autoPlayNextEpisode = true,
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    await tester.tap(find.byIcon(Symbols.settings_rounded));
    await page.settle();
    expect(remoteIn(tester, TvPlayerSettingsPanel), isTrue);

    page.mpv.plays(const Duration(minutes: 23, seconds: 45));
    await page.settle();
    expect(find.byType(UpNextCard), findsOneWidget);
    expect(remoteIn(tester, TvPlayerSettingsPanel), isTrue);
    await page.close();
  });

  testWidgets('the remote stays on the card of a video that failed', (
    tester,
  ) async {
    var answers = 0;
    final page = await PlayerPage.open(
      tester,
      platform: TargetPlatform.android,
      videos: (episode) {
        if (++answers > 1) throw Exception('the source is down');
        return PlayerPage.oneVideo(episode);
      },
    );
    page.mpv.plays(const Duration(minutes: 1));
    await page.settle();
    page.mpv.ends();
    await page.until(
      () => find.byType(PlaybackFailureCard).evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(seconds: 5));
    await page.settle();
    expect(remoteIn(tester, PlaybackFailureCard), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await page.settle();
    expect(remoteIn(tester, PlaybackFailureCard), isTrue);
    await page.close();
  });

  testWidgets("a source's own subtitle is ticked on its button, and pressed "
      'again is off', (tester) async {
    final page = await PlayerPage.open(
      tester,
      platform: TargetPlatform.android,
      videos: (episode) => [
        vid.Video(
          'https://v.test/1',
          '1080p',
          '',
          subtitles: [
            vid.Track(file: 'https://v.test/en.vtt', label: 'English'),
          ],
        ),
      ],
    );
    page.mpv
      ..plays(const Duration(minutes: 1))
      ..has(
        Tracks(
          video: videoTracks.video,
          audio: videoTracks.audio,
          subtitle: const [
            SubtitleTrack('1', 'Signs', 'en'),
            SubtitleTrack('2', 'English', 'English'),
          ],
        ),
      );
    await page.settle();
    expect(page.mpv.state.track.subtitle.id, 'https://v.test/en.vtt');

    await tester.tap(find.text('English'));
    await page.settle();
    expect(page.mpv.state.track.subtitle.id, 'no');
    await tester.tap(find.text('English'));
    await page.settle();
    expect(page.mpv.state.track.subtitle.id, '2');
    await page.close();
  });
}
