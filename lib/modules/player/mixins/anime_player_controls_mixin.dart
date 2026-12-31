import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/player/lines/player_lines.dart';
import 'package:mangayomi/modules/player/mixins/anime_mpv_bridge_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_playback_failure_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_settings_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_track_selection_mixin.dart';
import 'package:mangayomi/modules/player/utils/player_labels.dart';
import 'package:mangayomi/modules/player/utils/player_shortcuts.dart';
import 'package:mangayomi/modules/player/utils/seek_clamp.dart';
import 'package:mangayomi/modules/player/utils/track_list_builder.dart';
import 'package:mangayomi/modules/player/widgets/desktop_volume_button.dart';
import 'package:mangayomi/modules/player/widgets/mobile_player_controls_layout.dart';
import 'package:mangayomi/modules/player/widgets/pin_window_button.dart';
import 'package:mangayomi/modules/player/widgets/player_title.dart';
import 'package:mangayomi/modules/player/widgets/settings/settings_rows.dart';
import 'package:mangayomi/modules/player/widgets/tv_player_controls.dart';
import 'package:mangayomi/modules/reader_common/key_bindings.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/modules/reader_common/widgets/btn_chapter_list_dialog.dart';
import 'package:mangayomi/modules/reader_common/widgets/chapter_bar_title.dart';
import 'package:mangayomi/modules/widgets/skip_seconds_icon.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/learning_provider.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/providers/show_info_provider.dart';
import 'package:mangayomi/services/opened_videos.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:media_kit_video/media_kit_video_controls/src/controls/extensions/duration.dart';
import 'package:shiori/shiori.dart';

mixin AnimePlayerControlsMixin<T extends riv.ConsumerStatefulWidget>
    on
        riv.ConsumerState<T>,
        AnimeMpvBridgeMixin<T>,
        AnimeTrackSelectionMixin<T>,
        AnimePlaybackFailureMixin<T>,
        AnimePlayerSettingsMixin<T> {
  VideoController get videoController;
  ValueNotifier<Duration?> get tempPosition;

  ValueNotifier<bool> get controlsShown;
  ValueNotifier<int> get revealControls;
  FocusNode get controlsTvPanelFocus;
  bool get controlsHasNextEpisode => streamController.hasNextEpisode;
  VoidCallback get controlsGoBackToDetail;
  void openTitle();
  VoidCallback get controlsChangeFit;
  VoidCallback get controlsEnterPip;
  ValueChanged<bool> get controlsToggleFullscreen;
  VoidCallback get controlsOpenTvSettingsPanel;
  Widget castButton();

  void pauseWhileOpen(bool closed) {
    if (!closed || ReaderChapterNavigation.isNavigatingToChapter) {
      pausedWhileCovered = player.state.playing;
      player.pause();
    } else if (pausedWhileCovered) {
      pausedWhileCovered = false;
      player.play();
    }
  }

  VoidCallback? previousOrNext({required bool next}) {
    final episode = next
        ? controlsHasNextEpisode
        : streamController.hasPreviousEpisode;
    if (!episode && !fileChapters.has(next: next)) return null;
    return () {
      if (fileChapters.go(next: next) || !episode) return;
      mpvPushToNewEpisode(
        context,
        next
            ? streamController.getNextEpisode()
            : streamController.getPrevEpisode(),
      );
    };
  }

  Widget previousOrNextButton({required bool next}) => ListenableBuilder(
    listenable: fileChapters.changes,
    builder: (context, _) {
      final inFile = fileChapters.has(next: next);
      final l10n = context.l10n;
      return ShioriOverlayIconButton(
        tooltip: inFile
            ? (next ? l10n.next_chapter : l10n.previous_chapter)
            : soundOnly
            ? (next ? l10n.next_file : l10n.previous_file)
            : (next ? l10n.next_episode : l10n.previous_episode),
        size: 22,
        onPressed: previousOrNext(next: next),
        icon: Icon(
          next ? Symbols.skip_next_rounded : Symbols.skip_previous_rounded,
          fill: 1,
        ),
      );
    },
  );

  Widget chapterMarkWidget() {
    return ValueListenableBuilder(
      valueListenable: currentChapterMark,
      builder: (context, value, child) {
        final chapter = value == null
            ? null
            : chapterMarks.value.elementAtOrNull(value);
        if (chapter == null) return const SizedBox.shrink();
        final start = Duration(milliseconds: chapter.$2).label();
        final label = chapter.$1.trim().isEmpty
            ? start
            : "${chapter.$1} · $start";
        void onPressed() =>
            openPlayerSettings(context, section: PlayerSection.chapters);

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s4),
          child: PlayerPillButton(
            icon: Symbols.bookmark_rounded,
            label: label,
            tooltip: label,
            onTap: onPressed,
          ),
        );
      },
    );
  }

  String episodeLabel() {
    final manga = episode.manga.value;
    if (manga == null) return episode.name ?? '';
    return chapterDisplayName(
      episode,
      manga,
      context.l10n,
      byNumber: ref.watch(
        chapterNumberDisplayProvider.select((ids) => ids.contains(manga.id)),
      ),
      web: ref.episodeDetail(manga, episode),
    );
  }

  Widget tvControls() {
    final label = episodeLabel();
    return ListenableBuilder(
      listenable: fileChapters.changes,
      builder: (context, _) =>
          _tvControls(fileChapters.name(context.l10n) ?? label),
    );
  }

  Widget _tvControls(String label) {
    return TvPlayerControls(
      shown: controlsShown,
      player: player,
      revealControls: revealControls,
      title: episode.manga.value?.name ?? '',
      episodeLabel: label,
      sound: soundOnly,
      // pop, not maybePop: must skip the PopScope that handles remote Back
      onBack: controlsGoBackToDetail,
      onTitle: openTitle,
      onRestart: () => player.seek(Duration.zero),
      skip: ref.watch(defaultDoubleTapToSkipLengthStateProvider),
      onSkip: (seconds) => unawaited(seekBy(seconds)),
      onSettings: () {
        if (isTv) {
          controlsOpenTvSettingsPanel();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) controlsTvPanelFocus.requestFocus();
          });
        } else {
          openPlayerSettings(context);
        }
      },
      onPrevious: previousOrNext(next: false),
      onNext: previousOrNext(next: true),
      qualityListenable: selectedVideo,
      buildQualityOptions: buildTvQualityOptions,
      speedListenable: playbackSpeed,
      onSetSpeed: chooseSpeed,
      onPickSubtitle: (track) => unawaited(pickSubtitleTrack(track)),
      isSubtitleOn: (track) =>
          isSubtitleTrackSelected(track, effectiveSubtitleTrack),
    );
  }

  List<TrackOption> tvQualityOptions() {
    final videoQuality = buildVideoQualityOptions(
      player: player,
      videos: videos,
      isLocal: isLocal,
    );
    return videoQuality.map((quality) {
      final selected =
          selectedVideo.value!.videoTrack!.title == quality.videoTrack!.title ||
          isLocal;
      return (
        label: isLocal ? firstVideo.quality : quality.videoTrack!.title!,
        selected: selected,
        onTap: () {
          if (selectedVideo.value?.videoTrack?.id == quality.videoTrack?.id) {
            return;
          }
          switchVideo(quality);
        },
      );
    }).toList();
  }

  List<TrackOption> buildTvQualityOptions() => [
    if (!isLocal)
      for (final option in tvQualityOptions())
        (
          label: shortQualityLabel(option.label),
          selected: option.selected,
          onTap: option.onTap,
        ),
  ];

  List<TrackOption> tvSubtitleOptions() {
    final uniqueSubtitle = buildUniqueSubtitleOptions(
      player: player,
      video: firstVideo,
      isLocal: isLocal,
    );
    final effective = effectiveSubtitleTrack;
    return uniqueSubtitle.map((sub) {
      final isNone = sub.subtitle?.id == 'no';
      final title = isNone ? context.l10n.off : sub.title!;
      final selected = isNone
          ? (effective == null || effective.id == 'no')
          : isSubtitleTrackSelected(sub.subtitle, effective);
      return (
        label: title,
        selected: selected,
        onTap: () {
          try {
            unawaited(pickSubtitleTrack(sub.subtitle!));
          } catch (_) {}
        },
      );
    }).toList();
  }

  List<TrackOption> tvAudioOptions() {
    final uniqueAudio = buildUniqueAudioOptions(
      player: player,
      video: firstVideo,
      numbered: context.l10n.track_number,
    );
    final effective = effectiveAudioTrack;
    return uniqueAudio.map((aud) {
      final isNone = aud.audio?.id == "no";
      final title = isNone ? context.l10n.off : aud.title!;
      final selected = isNone
          ? (effective == null || effective.id == "no")
          : isAudioTrackSelected(aud.audio, effective);
      return (
        label: title,
        selected: selected,
        onTap: () {
          try {
            unawaited(pickAudioTrack(aud.audio!));
          } catch (_) {}
        },
      );
    }).toList();
  }

  bool usesCompactPortraitControls(BuildContext context) {
    return !isDesktop &&
        !isTv &&
        usesCompactPortraitPlayerControls(
          orientation: MediaQuery.orientationOf(context),
          width: MediaQuery.sizeOf(context).width,
        );
  }

  Widget desktopSeekButton(BuildContext context, int seconds) {
    final back = seconds < 0;
    final count = seconds.abs();
    return ShioriOverlayIconButton(
      tooltip: back
          ? context.l10n.shortcut_seek_back(count)
          : context.l10n.shortcut_seek_forward(count),
      size: 26,
      onPressed: () => seekBy(seconds),
      icon: SkipSecondsIcon(seconds: count, forward: !back),
    );
  }

  Widget btnToShowShareScreenshot(
    Chapter episode, {
    void Function(bool)? onChanged,
  }) {
    return IconButton(
      tooltip: context.l10n.share,
      onPressed: () async {
        onChanged?.call(false);
        await settingsShareScreenshot(context, episode);
        onChanged?.call(true);
      },
      icon: Icon(Icons.adaptive.share, color: Colors.white),
    );
  }

  Widget topButtonBar(BuildContext context, {Widget? instead, Widget? last}) {
    final compactPortrait = usesCompactPortraitControls(context);
    final sound = !isTv && soundOnly;

    Widget episodesButton() {
      return btnToShowChapterListDialog(
        context,
        context.l10n.episodes,
        episode,
        onChanged: (closed) {
          final size = MediaQuery.sizeOf(context);
          if (closed || size.width <= size.height) pauseWhileOpen(closed);
        },
        iconColor: Colors.white,
      );
    }

    final title = Padding(
      padding: EdgeInsetsDirectional.only(
        start: compactPortrait ? 0 : ShioriSpace.s8,
        end: ShioriSpace.s8,
      ),
      child: sound
          ? instead ?? const SizedBox.shrink()
          : Align(
              alignment: AlignmentDirectional.centerStart,
              child: PlayerTitle(
                onTap: isOpenedVideo(episode.manga.value) ? null : openTitle,
                child: ChapterBarTitle(chapter: episode, onImage: true),
              ),
            ),
    );

    Widget pipButton() => IconButton(
      tooltip: context.l10n.picture_in_picture,
      icon: const Icon(
        Symbols.picture_in_picture_alt_rounded,
        color: Colors.white,
      ),
      onPressed: controlsEnterPip,
    );

    return MobilePlayerTopSafeArea(
      isDesktop: isDesktop,
      child: MobilePlayerTopControlsLayout(
        compactPortrait: compactPortrait,
        backButton: ShioriOverlayIconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          size: 24,
          onPressed: controlsGoBackToDetail,
          icon: const BackButtonIcon(),
        ),
        title: title,
        wideActions: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isDesktop) const PinWindowButton(),
            if (isMobile && !isTv && !soundOnly) pipButton(),
            if (!sound) episodesButton(),
            castButton(),
            if (isDesktop && !sound)
              btnToShowShareScreenshot(episode, onChanged: pauseWhileOpen),
            ?last,
          ],
        ),
        portraitActions: MobilePlayerPortraitActionTheme(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isMobile && !isTv && !soundOnly) pipButton(),
              if (!sound)
                KeyedSubtree(
                  key: const ValueKey('mobile-player-portrait-episodes'),
                  child: episodesButton(),
                ),
              castButton(),
              ?last,
            ],
          ),
        ),
      ),
    );
  }

  Widget wrapWithPlayerShortcuts(Widget child) {
    void seekBy(int seconds) {
      player.seekClamped(Duration(seconds: seconds));
    }

    int skip() => ref.read(defaultDoubleTapToSkipLengthStateProvider);
    final bindings = ref.watch(keyBindingsStateProvider);
    final actions = <PlayerShortcut, VoidCallback>{
      PlayerShortcut.playPause: player.playOrPause,
      PlayerShortcut.seekBackLong: () => seekBy(-playerLongSeekSeconds),
      PlayerShortcut.seekForwardLong: () => seekBy(playerLongSeekSeconds),
      PlayerShortcut.skipIntro: () => seekBy(
        seriesPicks.introLength ??
            ref.read(defaultSkipIntroLengthStateProvider),
      ),
      PlayerShortcut.mute: () => toggleMute(player),
      PlayerShortcut.previousEpisode: () => previousOrNext(next: false)?.call(),
      PlayerShortcut.nextEpisode: () => previousOrNext(next: true)?.call(),
      PlayerShortcut.exitFullScreen: () => Navigator.maybePop(context),
      if (ref.watch(learningProvider.select((o) => o.lineButtons)))
        for (final (shortcut, by) in const [
          (PlayerShortcut.lineBack, -1),
          (PlayerShortcut.lineAgain, 0),
          (PlayerShortcut.lineNext, 1),
        ])
          shortcut: () => unawaited(PlayerLines.of(player)?.stepLine(by)),
    };
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        for (final MapEntry(key: shortcut, value: action) in actions.entries)
          for (final combo in bindings[shortcut]!) combo.activator: action,
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () {
          player.playOrPause();
        },
        const SingleActivator(LogicalKeyboardKey.mediaPlay): () {
          player.play();
        },
        const SingleActivator(LogicalKeyboardKey.mediaPause): () {
          player.pause();
        },
        // Arrow keys stay unbound: they move d-pad focus on TV
        const SingleActivator(LogicalKeyboardKey.mediaRewind): () =>
            seekBy(-skip()),
        const SingleActivator(LogicalKeyboardKey.mediaFastForward): () =>
            seekBy(skip()),
        const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () {
          if (mounted) previousOrNext(next: true)?.call();
        },
        const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () {
          if (mounted) previousOrNext(next: false)?.call();
        },
      },
      child: MouseRegion(
        onEnter: (_) => revealControls.value++,
        onHover: (_) => revealControls.value++,
        child: Listener(
          // Mouse only, on touch the tap hides the controls again
          onPointerDown: (event) {
            if (event.kind == PointerDeviceKind.mouse) revealControls.value++;
          },
          child: Focus(autofocus: true, onKeyEvent: onPlayerKey, child: child),
        ),
      ),
    );
  }

  KeyEventResult onPlayerKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      final k = event.logicalKey;
      final isNav =
          k == LogicalKeyboardKey.arrowUp ||
          k == LogicalKeyboardKey.arrowDown ||
          k == LogicalKeyboardKey.arrowLeft ||
          k == LogicalKeyboardKey.arrowRight ||
          k == LogicalKeyboardKey.select ||
          k == LogicalKeyboardKey.enter ||
          k == LogicalKeyboardKey.numpadEnter ||
          k == LogicalKeyboardKey.gameButtonA;
      if (isNav) revealControls.value++;
    }
    return KeyEventResult.ignored;
  }
}
