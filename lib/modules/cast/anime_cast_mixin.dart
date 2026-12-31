import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/modules/cast/cast_button.dart';
import 'package:mangayomi/modules/cast/cast_controller.dart';
import 'package:mangayomi/modules/cast/cast_media.dart';
import 'package:mangayomi/modules/cast/cast_screen.dart';
import 'package:mangayomi/modules/cast/cast_sheet.dart';
import 'package:mangayomi/modules/cast/cast_texts.dart';
import 'package:mangayomi/modules/cast/casting.dart';
import 'package:mangayomi/modules/player/mixins/anime_track_selection_mixin.dart';
import 'package:mangayomi/modules/player/utils/player_sleep.dart';
import 'package:mangayomi/modules/player/widgets/player_title.dart';
import 'package:mangayomi/modules/cast/cast_picture.dart';
import 'package:mangayomi/modules/widgets/sleep_panel.dart';
import 'package:mangayomi/modules/reader_common/widgets/chapter_bar_title.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shiori/shiori.dart';

mixin AnimeCastMixin<T extends riv.ConsumerStatefulWidget>
    on riv.ConsumerState<T>, AnimeTrackSelectionMixin<T>
    implements CastHost {
  late final cast = CastController(this);

  bool get isTorrent;
  bool get soundOnly;
  ValueNotifier<Duration> get position;
  ValueNotifier<Duration?> get total;
  ValueNotifier<double> get playbackSpeed;
  bool get castHasPrevious;
  bool get castHasNext;
  void castPrevious();
  void castNext();

  bool castInChapters({required bool next});
  void castLeave();

  void openTitle();

  void castMoved(CastStatus status);

  Listenable get castSkipChanges;

  void castEpisodeOver();

  void castUpdateNowPlaying();

  Widget castOffer();

  ShioriBarAction? castSkip(BuildContext context);

  Widget sleepPanel();
  Widget castSpeedPanel();

  VoidCallback? castEpisodes(BuildContext context);

  StreamSubscription<bool>? _castPlaying;
  bool _castShown = false;

  void initCast() {
    cast.addListener(_onCast);
    _castPlaying = player.stream.playing.listen((playing) {
      if (playing && cast.active) unawaited(player.pause());
    });
  }

  void disposeCast() {
    cast.removeListener(_onCast);
    unawaited(_castPlaying?.cancel());
    cast.dispose();
  }

  void _onCast() {
    if (!mounted) return;
    if (cast.active != _castShown) setState(() => _castShown = cast.active);
    castUpdateNowPlaying();
  }

  void _openCastSheet() =>
      unawaited(showCastSheet(context, cast, sound: soundOnly));

  Widget castButton() => isTv
      ? const SizedBox.shrink()
      : CastButton(cast: cast, onPressed: _openCastSheet);

  Widget castLayer() => ListenableBuilder(
    listenable: cast,
    builder: (context, _) {
      if (!cast.active) return const SizedBox.shrink();
      return BlockSemantics(
        child: riv.Consumer(
          builder: (context, ref, _) {
            ref.watch(defaultSkipIntroLengthStateProvider);
            return ListenableBuilder(
              listenable: Listenable.merge([castSkipChanges, playerSleep.said]),
              builder: (context, _) => CastScreen(
                cast: cast,
                title: PlayerTitle(
                  onTap: openTitle,
                  child: ChapterBarTitle(chapter: episode, onImage: true),
                ),
                sound: soundOnly,
                picture: CastPicture(episode: episode),
                skipSeconds: ref.watch(
                  defaultDoubleTapToSkipLengthStateProvider,
                ),
                onBack: castLeave,
                onDevices: _openCastSheet,
                onEpisodes: castEpisodes(context),
                skip: castSkip(context),
                sleepGlyph: SleepGlyph(playerSleep),
                sleepPanel: sleepPanel,
                speedPanel: castSpeedPanel,
                onPrevious: castHasPrevious ? castPrevious : null,
                onNext: castHasNext ? castNext : null,
                previousIsChapter: castInChapters(next: false),
                nextIsChapter: castInChapters(next: true),
                offer: castOffer(),
              ),
            );
          },
        ),
      );
    },
  );

  @override
  Future<CastSource> castSource() async {
    if (player.state.duration <= Duration.zero) {
      try {
        await player.stream.duration
            .firstWhere((d) => d > Duration.zero)
            .timeout(const Duration(seconds: 15));
      } catch (_) {}
    }
    initializeDefaultSubtitleAndAudioTracks();
    final native = player.platform;
    Future<String?> property(String name) async {
      if (native is! NativePlayer) return null;
      try {
        final value = await native.getProperty(name);
        return value.isEmpty ? null : value;
      } catch (_) {
        return null;
      }
    }

    final video = selectedVideo.value!;
    final local = isLocal;
    final manga = episode.manga.value!;
    final subtitles = _castSubtitles = [
      for (final track in [...?firstVideo.subtitles])
        if (track.file?.isNotEmpty ?? false) sourceSubtitle(track),
    ];
    int? shown;
    final current = effectiveSubtitleTrack;
    if (current != null && current.id != 'no' && current.id != 'auto') {
      final at = subtitles.indexWhere(
        (s) =>
            s.id == current.id || s.title != null && s.title == current.title,
      );
      if (at >= 0) {
        shown = at;
      } else if (current.uri || current.data) {
        shown = subtitles.length;
        subtitles.add(current);
      }
    }
    final picture =
        await property('current-tracks/video/albumart') != 'yes' &&
        await property('current-tracks/video/image') != 'yes';
    return CastSource(
      url: local ? firstVideo.originalUrl : video.videoTrack!.id,
      headers: local ? const {} : video.headers ?? const {},
      isLocal: local,
      isTorrent: isTorrent,
      container: await property('file-format'),
      videoCodec: picture ? await property('video-format') : null,
      pixelFormat:
          await property('video-params/hw-pixelformat') ??
          await property('video-params/pixelformat'),
      audioCodec: await property('audio-codec-name'),
      separateAudio: await property('current-tracks/audio/external') == 'yes',
      subtitles: [
        for (final s in subtitles) (s.title ?? s.language ?? s.id, s.id),
      ],
      subtitle: shown,
      title: manga.name ?? '',
      episode: episode.name ?? '',
      duration: player.state.duration > Duration.zero
          ? player.state.duration
          : total.value,
      sound: soundOnly,
    );
  }

  var _castSubtitles = <SubtitleTrack>[];

  @override
  void castSubtitlePicked(int? index) => unawaited(
    pickSubtitleTrack(
      index == null ? SubtitleTrack.no() : _castSubtitles[index],
    ),
  );

  @override
  Duration get castFrom => position.value;

  @override
  double get castSpeed => playbackSpeed.value;

  @override
  bool get castWasPlaying => player.state.playing;

  @override
  Future<void> castPauseHere() => player.pause();

  @override
  void castAt(CastStatus status) => castMoved(status);

  @override
  void castFinished() => castEpisodeOver();

  @override
  void castReturned(Duration at, {required bool play}) {
    if (!mounted) return;
    position.value = at;
    unawaited(() async {
      try {
        await player.seek(at);
        if (play && mounted) await player.play();
      } catch (_) {}
    }());
  }

  @override
  void castProblem(CastProblem problem) {
    if (!mounted) return;
    botToast(
      castProblemText(context.l10n, problem, sound: soundOnly),
      second: 5,
    );
  }
}
