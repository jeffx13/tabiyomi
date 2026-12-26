import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/player/providers/anime_player_controller_provider.dart';
import 'package:mangayomi/modules/player/utils/file_chapters.dart';
import 'package:mangayomi/modules/player/utils/seek_clamp.dart';
import 'package:mangayomi/modules/player/widgets/play_or_pause_button.dart';
import 'package:mangayomi/modules/player/widgets/player_overlay_surface.dart';
import 'package:mangayomi/modules/widgets/over_bar.dart';
import 'package:mangayomi/modules/widgets/skip_seconds_icon.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';

class SkipTurns {
  final back = ValueNotifier(0);
  final forward = ValueNotifier(0);

  void turn({required bool forward}) => (forward ? this.forward : back).value++;

  void dispose() {
    back.dispose();
    forward.dispose();
  }
}

class MobilePrimaryButtons extends StatelessWidget {
  const MobilePrimaryButtons({
    super.key,
    required this.videoStatekey,
    required this.streamController,
    required this.controller,
    required this.openEpisode,
    required this.skip,
    required this.turns,
    this.buffering = false,
    this.playPauseFocus,
    this.chapters,
  });

  final ChapterSteps? chapters;

  final GlobalKey<VideoState> videoStatekey;
  final AnimeStreamController streamController;
  final VideoController controller;
  final void Function(Chapter episode) openEpisode;
  final int skip;
  final SkipTurns turns;

  final bool buffering;
  final FocusNode? playPauseFocus;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isFullScreen = isFullscreen(context);
    void open(Chapter episode) {
      if (isFullScreen) videoStatekey.currentState?.exitFullscreen();
      openEpisode(episode);
    }

    Widget step({required bool next}) {
      final there = next
          ? streamController.hasNextEpisode
          : streamController.hasPreviousEpisode;
      final inFile = chapters?.has(next: next) ?? false;
      return ShioriOverlayIconButton(
        tooltip: inFile
            ? (next ? l10n.next_chapter : l10n.previous_chapter)
            : chapters?.soundOnly() ?? false
            ? (next ? l10n.next_file : l10n.previous_file)
            : (next ? l10n.next_episode : l10n.previous_episode),
        size: 30,
        onPressed: there || inFile
            ? () {
                if (chapters?.go(next: next) ?? false) return;
                if (!there) return;
                open(
                  next
                      ? streamController.getNextEpisode()
                      : streamController.getPrevEpisode(),
                );
              }
            : null,
        icon: Icon(
          next ? Symbols.skip_next_rounded : Symbols.skip_previous_rounded,
          fill: 1,
        ),
      );
    }

    Widget episode({required bool next}) => switch (chapters) {
      final steps? => ListenableBuilder(
        listenable: steps.changes,
        builder: (context, _) => step(next: next),
      ),
      null => step(next: next),
    };

    Widget seek({required bool forward}) => ShioriOverlayIconButton(
      tooltip: forward
          ? l10n.shortcut_seek_forward(skip)
          : l10n.shortcut_seek_back(skip),
      size: 34,
      onPressed: () {
        turns.turn(forward: forward);
        controller.player.seekClamped(
          Duration(seconds: forward ? skip : -skip),
        );
      },
      icon: SkipSecondsIcon(
        seconds: skip,
        forward: forward,
        turns: forward ? turns.forward : turns.back,
      ),
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: ClearOfPanel(
          child: Row(
            textDirection: TextDirection.ltr,
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              episode(next: false),
              seek(forward: false),
              Stack(
                alignment: Alignment.center,
                children: [
                  Opacity(
                    opacity: buffering ? 0 : 1,
                    child: CustomPlayOrPauseButton(
                      controller: controller,
                      focusNode: playPauseFocus,
                    ),
                  ),
                  if (buffering) const IgnorePointer(child: PlayerBuffering()),
                ],
              ),
              seek(forward: true),
              episode(next: true),
            ],
          ),
        ),
      ),
    );
  }
}
