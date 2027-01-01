import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/modules/player/widgets/raised_subtitles.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/modules/reader_common/other_places.dart';
import 'package:mangayomi/modules/reader_common/widgets/other_place_offer.dart';
import 'package:mangayomi/modules/player/widgets/book_chapters.dart';
import 'package:mangayomi/modules/player/mixins/anime_playback_failure_mixin.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/cast/anime_cast_mixin.dart';
import 'package:mangayomi/modules/cast/casting.dart';
import 'package:mangayomi/modules/downloads/download_ahead.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/modules/player/player_session.dart';
import 'package:mangayomi/modules/lookup/dark_lookup_card.dart';
import 'package:mangayomi/providers/learning_provider.dart';
import 'package:mangayomi/modules/player/providers/state_provider.dart';
import 'package:mangayomi/modules/player/mixins/anime_episode_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_kept_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_mpv_bridge_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_background_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_bar_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_controls_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_orientation_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_session_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_settings_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_skip_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_sleep_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_stall_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_track_selection_mixin.dart';
import 'package:mangayomi/modules/player/utils/player_lifecycle.dart';
import 'package:mangayomi/modules/player/utils/player_labels.dart';
import 'package:mangayomi/modules/player/utils/player_lock.dart';
import 'package:mangayomi/modules/player/utils/player_setup.dart';
import 'package:mangayomi/modules/player/utils/danmaku_link.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/player/utils/subtitle_auto.dart';
import 'package:mangayomi/modules/player/find_subtitles/subtitle_providers.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/local_books/opened_files.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/modules/player/widgets/desktop.dart';
import 'package:mangayomi/modules/player/widgets/gesture_hint_overlay.dart';
import 'package:mangayomi/modules/player/widgets/mobile.dart';
import 'package:mangayomi/modules/player/widgets/mobile_player_controls_layout.dart';
import 'package:mangayomi/modules/player/widgets/picture_panel.dart';
import 'package:mangayomi/modules/player/widgets/player_notices.dart';
import 'package:mangayomi/modules/player/widgets/series_end_card.dart';
import 'package:mangayomi/modules/player/widgets/subtitle_view.dart';
import 'package:mangayomi/modules/player/widgets/tv_player_settings_panel.dart';
import 'package:mangayomi/modules/player/widgets/video_layers.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/download_manager/delete_after_reading.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/system_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shiori/shiori.dart';

class AnimeStreamPage extends riv.ConsumerStatefulWidget {
  final List<vid.Video> videos;
  final Chapter episode;
  final String defaultSubtitle;
  final bool isLocal;
  final bool isTorrent;
  final Directory? mpvDirectory;
  final void Function(bool) desktopFullScreenPlayer;
  final VoidCallback onEpisodeReplacement;

  final void Function(Chapter episode) onEpisodeChanged;

  final bool continuing;

  final int heightCap;

  final PlayerSession session;

  final bool kept;
  const AnimeStreamPage({
    super.key,
    required this.session,
    required this.kept,
    required this.defaultSubtitle,
    required this.isLocal,
    required this.videos,
    required this.episode,
    required this.isTorrent,
    required this.desktopFullScreenPlayer,
    required this.onEpisodeReplacement,
    required this.onEpisodeChanged,
    this.continuing = false,
    this.heightCap = 0,
    required this.mpvDirectory,
  });

  @override
  riv.ConsumerState<AnimeStreamPage> createState() => _AnimeStreamPageState();
}

class _AnimeStreamPageState extends riv.ConsumerState<AnimeStreamPage>
    with
        TickerProviderStateMixin,
        WidgetsBindingObserver,
        AnimePlayerSessionMixin,
        AnimeMpvBridgeMixin,
        AnimeTrackSelectionMixin,
        AnimePlaybackFailureMixin,
        AnimeStallMixin,
        AnimeSkipMixin,
        AnimeSleepMixin,
        AnimePlayerSettingsMixin,
        AnimeCastMixin,
        AnimePlayerControlsMixin,
        AnimePlayerBarMixin,
        AnimePlayerOrientationMixin,
        AnimePlayerBackgroundMixin,
        AnimeEpisodeMixin,
        AnimeKeptMixin {
  late bool _showGestureHint = !isDesktop && !isTv && shouldShowGestureHint();

  bool _cameBack = false;

  riv.ProviderSubscription<PlayerSubtitleSettings>? _subSettingsSub;
  int lastRpcTimestampUpdate = DateTime.now().millisecondsSinceEpoch;

  late final StreamSubscription<Duration> _currentPositionSub;
  late final StreamSubscription<String> _playerErrorSub;
  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<Track>? _trackSub;
  late final StreamSubscription<Duration> _currentTotalDurationSub;
  late final StreamSubscription<bool> _completed;
  late final StreamSubscription<bool> _playingSub;

  bool _tvSettingsOpen = false;
  final FocusNode _tvVideoFocus = FocusNode(debugLabel: 'tvVideoFrame');
  final FocusNode _tvPanelFocus = FocusNode(debugLabel: 'tvPanelHeader');

  @override
  RemotePlayback? get backgroundRemote => cast.active ? cast : null;
  @override
  bool get playbackFailed => playbackFailure.value != null;
  @override
  late final Listenable backgroundTroubles = Listenable.merge([
    playbackFailure,
    offline,
  ]);
  @override
  String? get backgroundTrouble {
    if (offline.value) return context.l10n.no_internet;
    final failure = playbackFailure.value;
    if (failure == null) return null;
    final file = isLocal ? videos.first.originalUrl : null;
    final gone =
        file != null &&
        !isLentFilm(file) &&
        !File(file.startsWith('file:') ? Uri.parse(file).toFilePath() : file)
            .existsSync();
    return failure.said ??
        (gone ? context.l10n.lock_file_gone : context.l10n.lock_stream_ended);
  }

  @override
  void castUpdateNowPlaying() => remoteMoved();
  @override
  Widget castOffer() => _skipOffer();
  @override
  VoidCallback get controlsGoBackToDetail => goBackToDetail;
  @override
  VoidCallback get controlsChangeFit => changeFit;
  @override
  VoidCallback get controlsEnterPip =>
      () => pip.enter(videoController, autoEnter: _pipOnLeave);
  @override
  ValueChanged<bool> get controlsToggleFullscreen =>
      (isFullscreen) =>
          switchFullscreen(isFullscreen, widget.desktopFullScreenPlayer);
  @override
  VoidCallback get controlsOpenTvSettingsPanel =>
      () => setState(() => _tvSettingsOpen = true);
  @override
  FocusNode get controlsTvPanelFocus => _tvPanelFocus;

  void _updateRpcTimestamp() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (lastRpcTimestampUpdate + 5000 < now) {
      if (total.value != null) {
        discord?.updateChapterTimestamp(position.value, total.value!);
      }
      lastRpcTimestampUpdate = now;
    }
  }

  DanmakuLink? _danmaku;
  Chapter? _danmakuOf;
  int _searches = 0;

  @override
  void followSearches({bool again = false}) {
    _followLines();
    if (soundOnly || !again && identical(_danmakuOf, episode)) return;
    final turn = ++_searches;
    _danmaku?.dispose();
    final of = _danmakuOf = episode;
    _danmaku = DanmakuLink(ref, episode, player, seriesPicks);
    unawaited(
      followSubtitle(
        episode: of,
        player: player,
        videos: videos,
        picks: seriesPicks,
        searchOf: ref.read(subtitleSearchProvider),
        current: () => mounted && turn == _searches,
        addSecond: lines.addSecond,
        ownLines: lines.ownLines,
        add: (track, file) async {
          lines.files[file.path] = file.lines;
          if (file.timedAnew) resetSubtitleTiming();
          await addSubtitleTrack(track);
          if (!mounted) return;
          if (cast.active) unawaited(cast.reloadTracks());
          botToast(
            context.l10n.subtitle_loaded(file.hit.source.label),
            actions: [
              ShioriToastAction(
                context.l10n.group_subtitles,
                () => openPlayerSettings(
                  context,
                  section: PlayerSection.subtitle,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _followLines() => lines.follow(
    episode: episode.id,
    video: firstVideo,
    inPip: pip.shown.value,
    soundOnly: soundOnly,
  );

  @override
  void initState() {
    super.initState();
    record.lookingFrom = lookedAt;
    pip.shown.addListener(_followLines);
    ref.listenManual(learningProvider, (_, _) => unawaited(lines.update()));
    selectedVideo.addListener(_followLines);
    fit.addListener(
      () => ref.read(playerVideoFitStateProvider.notifier).set(fit.value),
    );
    selectedVideo.addListener(() {
      if (isLocal) return;
      sourcePicks.quality = selectedVideo.value?.videoTrack?.title;
    });
    record.watched.start();
    videoController = setup.createController(player);
    if (player.platform case final NativePlayer mpv) {
      setup.followSound(mpv.setProperty);
    }
    try {
      final defaultSkipIntroLength = ref.read(
        defaultSkipIntroLengthStateProvider,
      );
      unawaited(
        setMpvInt(
          player.platform as NativePlayer,
          introLengthProperty,
          seriesPicks.introLength ?? defaultSkipIntroLength,
        ),
      );
    } catch (_) {}
    if (!widget.kept) {
      _setSystemUI();
      if (isDesktop || sound != null) _startScreen(soundOnly);
    }
    _currentPositionSub = player.stream.position.listen(onPlayerPosition);
    _playerErrorSub = player.stream.error.listen(reportPlaybackError);
    startBackground();
    startSleep();
    startSkips();
    chapterMarks.addListener(keepFileChapters);
    startStallWatch();
    (player as PlaysOnPlayer).playOn = playOnInstead;
    _tracksSub = player.stream.tracks.listen((tracks) {
      if (isSoundOnly(tracks) case final said?) _tracksSaid(said);
      unawaited(fileChapters.read());
      syncActiveAudioTrackFromMpv();
      syncActiveSubtitleTrackFromMpv();
    });
    _trackSub = player.stream.track.listen((_) {
      syncActiveAudioTrackFromMpv();
      syncActiveSubtitleTrackFromMpv();
    });
    _completed = player.stream.completed.listen(onCompleted);
    _playingSub = player.stream.playing.listen((_) => _keepScreenOn());
    initCast();
    startKept();
    _currentTotalDurationSub = player.stream.duration.listen((duration) {
      total.value = duration;
      unawaited(fileChapters.read());
      discord?.updateChapterTimestamp(position.value, duration);
    });
    loadAndroidFont().then((_) {
      if (!mounted) return;
      openMedia(
        selectedVideo.value!,
        from: position.value,
        play: startsPlaying,
      );
      if (widget.isTorrent) {
        Future.delayed(const Duration(seconds: 10)).then((_) {
          if (mounted) {
            openMedia(
              selectedVideo.value!,
              play: record.reached ? player.state.playing : startsPlaying,
            );
          }
        });
      }
      setPlaybackSpeed(
        seriesPicks.speed ?? ref.read(defaultPlayBackSpeedStateProvider),
      );
      unawaited(lookUpSkips());
    });
    initCustomButton();
    discord?.showChapterDetails(ref, episode);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) downloadAhead(ref, episode);
    });
    position.addListener(_updateRpcTimestamp);
    subDelayController.addListener(onSubDelayChanged);
    subSpeedController.addListener(onSubSpeedChanged);
    audioDelayController.addListener(onAudioDelayChanged);
    if (setup.useLibass) {
      _subSettingsSub = ref.listenManual(subtitleSettingsStateProvider, (
        previous,
        next,
      ) {
        unawaited(applySubtitleSettingsToMpv(next));
      });
    }
    WidgetsBinding.instance.addObserver(this);
    followSearches();
  }

  void _startScreen(bool sound) => startScreen(
    continuing: widget.continuing,
    onFullscreen: widget.desktopFullScreenPlayer,
    sound: sound,
  );

  void _setSystemUI() => setPlayerSystemUI(sound: soundOnly && !isTv);

  void _tracksSaid(bool only) {
    seriesPicks.sound = only;
    SeriesPicks.keepSound(episode.manga.value?.sourceId, only);
    final before = sound;
    if (only == before || !mounted) return;
    final changed = only != (before ?? false);
    setState(() {
      sound = only;
      // Video reads its PiP settings only once, so rebuild it
      if (changed) videoKey = GlobalKey<VideoState>();
    });
    _followLines();
    _keepScreenOn();
    if (player.state.playing) rememberHeard();
    if (changed) soundOnlyKnown();
    if (kept) {
      if (!only) widget.session.end();
      return;
    }
    if (changed) _setSystemUI();
    if (before == null && !isDesktop) {
      _startScreen(only);
    } else if (changed) {
      turnScreenFor(sound: only);
    }
    if (changed) unawaited(lookUpSkips());
  }

  /// media_kit's wakelock turns off when a download releases its own
  void _keepScreenOn() => player.state.playing && !soundOnly
      ? KeepAwake.hold(this)
      : KeepAwake.release(this);

  @override
  void didUpdateWidget(AnimeStreamPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.videos, oldWidget.videos)) {
      episode = widget.episode;
      videos = widget.videos;
      isLocal = widget.isLocal;
    }
    followSearches();
    if (kept) return;
    _setSystemUI();
    if (oldWidget.kept) {
      _cameBack = true;
      _startScreen(soundOnly);
      discord?.showChapterDetails(ref, episode);
    }
  }

  bool get _pipOnLeave =>
      !isTv && !soundOnly && !cast.active && ref.read(pipOnLeaveStateProvider);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    handleAppLifecycle(state);
    if (state == AppLifecycleState.resumed) cast.resumed();
  }

  void _onPipEvent(PipEvent event) => pip.onEvent(
    event,
    onClosed: () {
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        record.watched.stop();
        saveProgress(history: true);
      }
    },
  );

  @override
  void dispose() {
    _danmaku?.dispose();
    playbackFailure.dispose();
    _tvVideoFocus.dispose();
    _tvPanelFocus.dispose();
    record.watched.stop();
    KeepAwake.release(this);
    position.removeListener(_updateRpcTimestamp);
    subDelayController.removeListener(onSubDelayChanged);
    audioDelayController.removeListener(onAudioDelayChanged);
    subSpeedController.removeListener(onSubSpeedChanged);
    _subSettingsSub?.close();
    WidgetsBinding.instance.removeObserver(this);
    videosAhead.close();
    saveProgress(history: true);
    fileChapters.close();
    disposeCast();
    if (isDesktop && setup.rememberVolume) {
      final volume = player.state.volume;
      settingsRepository.update((s) => s.playerVolume = volume);
    }
    final playerCleanup = disposePlaybackSession(
      listenerCancellations: [
        _completed.cancel(),
        _playingSub.cancel(),
        _currentPositionSub.cancel(),
        _playerErrorSub.cancel(),
        _currentTotalDurationSub.cancel(),
        if (_tracksSub != null) _tracksSub!.cancel(),
        if (_trackSub != null) _trackSub!.cancel(),
      ],
      beforeDisposePlayer: isWindows
          ? () => Future<void>.delayed(const Duration(milliseconds: 250))
          : null,
      disposePlayer: player.dispose,
    );
    // The file may be deleted, wait for the player to release it
    unawaited(
      playerCleanup
          .catchError((_) {})
          .whenComplete(PendingDownloadDeletions.flush),
    );
    stopKept();
    disposeSkips();
    stopStallWatch();
    disposeEpisodes();
    disposeSession();
    if (!isDesktop && !widget.kept) stopOrientation();
    stopBackground(
      toNextVideo:
          !widget.kept && ReaderChapterNavigation.isNavigatingToChapter,
    );
    stopSleep();
    if (!widget.kept) idleOnDiscord();
    streamController.keepAliveLink?.close();
    super.dispose();
  }

  Widget _skipOffer() => SkipOfferPill(
    offer: skipOffer,
    undo: skipUndo,
    onSkip: skipPart,
    onUndo: undoSkip,
    remoteBusy: _remoteBusy,
  );

  bool _remoteBusy() => controlsShown.value || _tvSettingsOpen;

  VoidCallback? get _onServers => !isLocal && videos.length > 1
      ? () => openPlayerSettings(context, section: PlayerSection.quality)
      : null;

  Widget _controls(int skipIntroLength) {
    if (sound == null) {
      return PlayerWaiting(
        player: player,
        failure: playbackFailure,
        onBack: goBackToDetail,
        onServers: _onServers,
      );
    }
    if (isTv && ref.read(tvPlayerStyleProvider)) {
      return Stack(
        fit: StackFit.expand,
        children: [
          ValueListenableBuilder(
            valueListenable: controlsShown,
            builder: (context, shown, _) => RaisedSubtitles(
              controller: videoController,
              raised: shown && !_tvSettingsOpen,
              drawn: !soundOnly,
              fit: fit,
            ),
          ),
          if (!_tvSettingsOpen) tvControls(),
        ],
      );
    }
    if (isDesktop || isTv) {
      return DesktopControllerWidget(
        shown: controlsShown,
        videoController: videoController,
        topButtonBarWidget: topButtonBar(context),
        videoStatekey: videoKey,
        bottomButtonBarWidget: desktopBottomButtonBar(context),
        streamController: streamController,
        seekToWidget: isTv
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: ShioriSpace.s12,
                ),
                child: Row(children: [seekToWidget()]),
              )
            : const SizedBox.shrink(),
        held: controlsHeld,
        soundPage: soundOnly && !isTv ? soundPage : null,
        tempDuration: (value) {
          tempPosition.value = value;
        },
        skipIntroLength: () => seriesPicks.introLength ?? skipIntroLength,
        desktopFullScreenPlayer: widget.desktopFullScreenPlayer,
        chapterMarks: chapterMarks,
        fit: fit,
        revealControls: revealControls,
        skipRanges: skipRanges,
        scrubPreview: scrubPreview,
        openEpisode: goToEpisode,
        chapters: fileChapters,
        fetching: fetchingFile,
        onServers: _onServers,
      );
    }
    return MobileControllerWidget(
      shown: controlsShown,
      videoController: videoController,
      topButtonBarWidget: topButtonBar(context),
      videoStatekey: videoKey,
      bottomButtonBarWidget: mobileBottomButtonBar(context),
      chapterMark: chapterMarkWidget(),
      streamController: streamController,
      revealControls: revealControls,
      chapterMarks: chapterMarks,
      isLocked: playerLocked,
      fit: fit,
      skipRanges: skipRanges,
      scrubPreview: scrubPreview,
      openEpisode: goToEpisode,
      chapters: fileChapters,
      fetching: fetchingFile,
      onServers: _onServers,
      onPinch: ({required fill}) =>
          showFit(fill ? BoxFit.cover : BoxFit.contain),
      soundPage: soundOnly && !isTv ? soundPage : null,
      held: controlsHeld,
      panel: panelRoom,
      failure: playbackFailure,
      cameBack: _cameBack,
    );
  }

  PanelRoom _givenUp(BuildContext context, PanelRoom room, BoxFit fit) {
    if (room.bottom == 0) return room;
    final screen = MediaQuery.sizeOf(context);
    final PlayerState(:width, :height) = player.state;
    final picture = shownSize(
      fit,
      Size((width ?? 1920).toDouble(), (height ?? 1080).toDouble()),
      screen,
    ).height;
    return (screen.height + picture) / 2 > screen.height - room.bottom
        ? room
        : PanelRoom.zero;
  }

  Widget _picture(
    BuildContext context,
    PanelRoom room,
    BoxFit shownFit,
    int skipIntroLength,
  ) {
    final docked = isTv && _tvSettingsOpen;
    final taken = _givenUp(context, room, shownFit);
    final contained = docked || taken != PanelRoom.zero;
    return AnimatedPositionedDirectional(
      duration: ShioriMotion.of(context, ShioriMotion.standard),
      curve: ShioriMotion.standardCurve,
      start: 0,
      top: 0,
      end: taken.end,
      bottom: taken.bottom,
      child: MediaQuery.removePadding(
        context: context,
        removeBottom: taken.bottom > 0,
        removeRight:
            taken.end > 0 && Directionality.of(context) == TextDirection.ltr,
        removeLeft:
            taken.end > 0 && Directionality.of(context) == TextDirection.rtl,
        child: Video(
          pip: PipConfig(
            autoEnter: _pipOnLeave,
            skip: Duration(
              seconds: ref.watch(defaultDoubleTapToSkipLengthStateProvider),
            ),
          ),
          onPipEvent: _onPipEvent,
          pauseUponEnteringBackgroundMode: false,
          wakelock: false,
          subtitleViewConfiguration: SubtitleViewConfiguration(
            visible: false,
            style: subtitleTextStyle(ref),
          ),
          fit: contained ? BoxFit.contain : shownFit,
          key: videoKey,
          controls: (state) => VideoLayers(
            controls: Visibility(
              visible: !(_showGestureHint && sound == false),
              maintainState: true,
              child: _controls(skipIntroLength),
            ),
            contained: contained,
            adjusting: room != PanelRoom.zero,
            soundOnly: soundOnly,
            softwareOutput: setup.softwareVideoOutput,
            player: player,
            episode: episode,
            fit: fit,
            picks: seriesPicks,
            inPip: pip.shown,
            controlsShown: controlsShown,
            video: selectedVideo,
          ),
          controller: videoController,
          width: docked ? null : context.width(1),
          height: docked ? null : context.height(1),
        ),
      ),
    );
  }

  Widget _videoPlayer(BuildContext context) {
    final shownFit = fit.value;
    applyFit(shownFit);
    final skipIntroLength = ref.read(defaultSkipIntroLengthStateProvider);
    final docked = isTv && _tvSettingsOpen;
    final Widget stack = Stack(
      children: [
        const SizedBox.expand(),
        if (videoTextureVisible)
          ValueListenableBuilder(
            valueListenable: panelRoom,
            builder: (context, room, _) =>
                _picture(context, room, shownFit, skipIntroLength),
          ),
        Positioned.fill(
          child: ValueListenableBuilder(
            valueListenable: scrubPreview.picture,
            builder: (_, picture, offers) => Visibility(
              visible: picture == null,
              maintainState: true,
              maintainAnimation: true,
              child: offers!,
            ),
            child: PlayerOffers(
              besidePadlock: !isDesktop && !isTv,
              atTop: soundOnly && !isTv,
              skip: _skipOffer(),
              upNext: !hasNextEpisode
                  ? null
                  : UpNextOffer(
                      sound: soundOnly,
                      stay: stayOnEpisode,
                      endsIn: endsIn,
                      goesOn: () => goesOn,
                      next: streamController.getNextEpisode,
                      remoteBusy: _remoteBusy,
                      onPlayNow: playOn,
                      onStay: () {
                        stayOnEpisode.value = true;
                        keepEnding();
                      },
                    ),
            ),
          ),
        ),
        Positioned(
          key: const ValueKey('otherPlace'),
          left: 0,
          right: 0,
          top: soundOnly && !isTv
              ? MediaQuery.viewPaddingOf(context).top +
                    (MediaQuery.orientationOf(context) == Orientation.landscape
                        ? ShioriSpace.s4
                        : kToolbarHeight)
              : null,
          bottom: soundOnly && !isTv
              ? null
              : MediaQuery.viewPaddingOf(context).bottom +
                    PlayerOffers.roomOf(context) -
                    ShioriSpace.s48,
          child: StreamBuilder(
            stream: player.stream.position,
            builder: (context, _) => Center(
              child: OtherPlaceOffer(
                mangaId: episode.mangaId,
                chapterId: episode.id,
                here: placeInFile.inSeconds,
                offer: (place) => videoPlaceOffer(
                  context,
                  place,
                  chapterId: episode.id,
                  playing: player.state.playing,
                  at: placeInFile,
                  seek: skipSeek,
                  open: () {
                    final next = chapterRepository.findByIdSync(
                      place.chapterId,
                    );
                    if (next != null) pushToNewEpisode(context, next);
                  },
                ),
              ),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: controlsHeld,
          builder: (_, held, notice) =>
              Visibility(visible: !held, maintainState: true, child: notice!),
          child: PlaybackFailureNotice(
            failure: playbackFailure,
            offline: offline,
            source: isLocal ? null : episode.manga.value?.source,
            onOtherSources: otherSourcesAction,
          ),
        ),
        Positioned.fill(
          child: ListenableBuilder(
            listenable: Listenable.merge([seriesOver, playerLocked]),
            builder: (context, _) => !seriesOver.value || playerLocked.value
                ? const SizedBox.shrink()
                : SeriesEndCard(
                    manga: episode.manga.value!,
                    locked: streamController.lockedNext,
                    onOpen: (next) => pushToNewEpisode(context, next),
                    onClose: () => seriesOver.value = false,
                  ),
          ),
        ),
        PlaybackStallNotice(
          stall: stall,
          offline: offline,
          failure: playbackFailure,
          onOtherSources: otherSourcesAction,
        ),
        Positioned.fill(child: castLayer()),
        DarkLookupCard(
          lookup: lines.card,
          onClose: lines.close,
          onRoom: (height) => panelRoom.value = height == 0
              ? PanelRoom.zero
              : PanelRoom.only(bottom: height),
        ),
        if (_showGestureHint && sound == false)
          Positioned.fill(
            child: ValueListenableBuilder(
              valueListenable: pip.shown,
              builder: (_, inPip, hint) =>
                  inPip ? const SizedBox.shrink() : hint!,
              child: GestureHintOverlay(
                onDismiss: () {
                  markGestureHintSeen();
                  setState(() => _showGestureHint = false);
                },
              ),
            ),
          ),
      ],
    );
    if (!docked) return stack;
    return ColoredBox(
      color: Colors.black,
      child: Row(
        textDirection: TextDirection.ltr,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(ShioriSpace.s16),
              child: TvVideoFocusFrame(
                accent: context.shiori.color.accentInk,
                player: player,
                focusNode: _tvVideoFocus,
                onSelect: () => player.playOrPause(),
                onExitRight: () => _tvPanelFocus.requestFocus(),
                child: stack,
              ),
            ),
          ),
          TvPlayerSettingsPanel(
            player: player,
            speedListenable: playbackSpeed,
            onSetSpeed: chooseSpeed,
            selectedShaderListenable: selectedShader,
            qualityOptions: tvQualityOptions,
            subtitleOptions: tvSubtitleOptions,
            audioOptions: tvAudioOptions,
            headerFocusNode: _tvPanelFocus,
            onExitLeft: () => _tvVideoFocus.requestFocus(),
            onClose: () => setState(() => _tvSettingsOpen = false),
            mpvConfig: setup.useMpvConfig,
            sound: soundOnly,
            chapterMarks: chapterMarks,
            currentChapterMark: currentChapterMark,
            onSeek: (to) => unawaited(player.seek(to)),
            sleepStops: sleepStops,
            onSleep: setSleep,
            files: soundOnly
                ? (row, onDone) => BookChapters(
                    episode: episode,
                    chapters: fileChapters,
                    player: player,
                    onPlay: playFrom,
                    onOpen: goToEpisode,
                    onDone: onDone,
                    row: row,
                  )
                : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.kept) return const SizedBox.shrink();
    final body = _videoPlayer(context);
    // media_kit binds keys on desktop only, phone and TV need them too
    final content = Scaffold(
      backgroundColor: Colors.black,
      body: isDesktop ? body : wrapWithPlayerShortcuts(body),
    );

    if (isDesktop) return content;

    return ValueListenableBuilder<bool>(
      valueListenable: playerLocked,
      builder: (context, isLocked, _) {
        return PopScope(
          canPop: !isLocked,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) {
              revealControls.value++;
            }
          },
          child: content,
        );
      },
    );
  }
}
