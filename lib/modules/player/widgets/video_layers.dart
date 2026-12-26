import 'package:mangayomi/modules/player/utils/video_prefs.dart';
import 'package:mangayomi/modules/player/widgets/stream_stats.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/player/lines/line_layer.dart';
import 'package:mangayomi/modules/player/lines/player_lines.dart';
import 'package:mangayomi/modules/player/widgets/danmaku_layer.dart';
import 'package:mangayomi/modules/player/widgets/video_filters_section.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shiori/shiori.dart';

class VideoLayers extends StatelessWidget {
  const VideoLayers({
    super.key,
    required this.controls,
    required this.contained,
    required this.adjusting,
    required this.soundOnly,
    required this.softwareOutput,
    required this.player,
    required this.episode,
    required this.fit,
    required this.picks,
    required this.inPip,
    required this.controlsShown,
    required this.video,
  });

  final ValueListenable<VideoPrefs?> video;

  final Widget controls;

  final bool contained;

  final bool adjusting;
  final bool soundOnly;
  final bool softwareOutput;
  final Player player;
  final Chapter episode;
  final ValueListenable<BoxFit> fit;
  final SeriesPicks picks;
  final ValueListenable<bool> inPip;
  final ValueListenable<bool> controlsShown;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (soundOnly && isTv)
        Padding(
          padding: const EdgeInsets.all(ShioriSpace.s32),
          child: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(ShioriShape.cover),
              child: riv.Consumer(
                builder: (_, ref, _) => Image(
                  image: resolveCoverImage(episode.manga.value!, ref),
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      if (softwareOutput) const SoftwareVideoFilterLayer(),
      if (!soundOnly || isTv) _comments(),
      controls,
      if (!soundOnly)
        if (PlayerLines.of(player) case final lines?)
          LineLayer(
            lines: lines,
            episode: episode,
            controlsShown: controlsShown,
            panelOpen: adjusting,
            fit: fit,
            contained: contained,
          ),
      if (!soundOnly)
        riv.Consumer(
          builder: (_, ref, _) => ref.watch(streamStatsStateProvider)
              ? ValueListenableBuilder(
                  valueListenable: inPip,
                  builder: (_, inPip, _) => inPip
                      ? const SizedBox.shrink()
                      : StreamStatsLine(
                          player: player,
                          video: video,
                          fit: fit,
                          controlsShown: controlsShown,
                        ),
                )
              : const SizedBox.shrink(),
        ),
      if (soundOnly && !isTv) IgnorePointer(child: _comments()),
    ],
  );

  Widget _comments() => ValueListenableBuilder(
    valueListenable: inPip,
    builder: (_, inPip, comments) => Visibility(
      visible: !(inPip && isAndroid),
      maintainState: true,
      child: comments!,
    ),
    child: ValueListenableBuilder(
      valueListenable: controlsShown,
      builder: (_, shown, comments) => AnimatedOpacity(
        opacity: shown && !adjusting ? Alphas.disabled : 1,
        duration: ShioriMotion.fast,
        child: comments,
      ),
      child: ValueListenableBuilder(
        valueListenable: fit,
        builder: (_, fit, _) => DanmakuLayer(
          player: player,
          episode: episode,
          fit: contained ? BoxFit.contain : fit,
          picks: picks,
        ),
      ),
    ),
  );
}
