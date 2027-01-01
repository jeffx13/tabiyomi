import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/reader_common/open_title_page.dart';
import 'package:mangayomi/modules/player/mixins/anime_playback_failure_mixin.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/cast/anime_cast_mixin.dart';
import 'package:mangayomi/modules/cast/casting.dart';
import 'package:mangayomi/modules/downloads/download_ahead.dart';
import 'package:mangayomi/modules/player/anime_stream_page.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_orientation_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_session_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_skip_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_sleep_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_stall_mixin.dart';
import 'package:mangayomi/modules/player/mixins/anime_track_selection_mixin.dart';
import 'package:mangayomi/modules/player/providers/anime_player_controller_provider.dart';
import 'package:mangayomi/modules/player/providers/auto_play_next_provider.dart';
import 'package:mangayomi/modules/player/utils/episode_end.dart';
import 'package:mangayomi/modules/player/utils/playback_media.dart';
import 'package:mangayomi/modules/player/utils/player_lifecycle.dart';
import 'package:mangayomi/modules/player/utils/player_sleep.dart';
import 'package:mangayomi/modules/player/utils/video_prefs.dart';
import 'package:mangayomi/modules/player/utils/videos_ahead.dart';
import 'package:mangayomi/modules/player/widgets/up_next_card.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/modules/player/utils/server_choice.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/services/now_playing.dart';
import 'package:mangayomi/services/opened_videos.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/download_manager/delete_after_reading.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/desktop_window.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/system_ui.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

mixin AnimeEpisodeMixin
    on
        riv.ConsumerState<AnimeStreamPage>,
        AnimePlayerSessionMixin,
        AnimeTrackSelectionMixin<AnimeStreamPage>,
        AnimePlaybackFailureMixin<AnimeStreamPage>,
        AnimeStallMixin<AnimeStreamPage>,
        AnimeSkipMixin<AnimeStreamPage>,
        AnimeSleepMixin<AnimeStreamPage>,
        AnimeCastMixin<AnimeStreamPage> {
  void sayOnLockScreen(String? notice);

  void followSearches({bool again = false});

  /// Media that never played stays at 0, don't resume from that
  late Duration _start = position.value;

  @override
  Duration get placeInFile => record.reached ? position.value : _start;

  bool _fromStart = false;
  @override
  bool get atItsPlace => _fromStart;
  @override
  (Manga, Chapter) get countedEpisode => streamController.counted(episode);

  var _openings = 0;

  /// The player reports the previous file while ads are looked up
  bool _looking = false;

  /// Cutting ads would desync the source's separate audio files
  bool _mayHaveAds(String address) =>
      !isLocal &&
      !videos.any((v) => v.audios?.isNotEmpty ?? false) &&
      HlsProxyService.instance.looksForAds(address);

  void _lookAhead(VideoList next) {
    final (videos, isLocal, _, _) = next;
    if (isLocal || videos.isEmpty) return;
    final video = videoWithin(
      videos,
      videoOfQuality(
        videos,
        sourcePicks.quality,
        server: sourcePicks.heldServer,
      ),
      heightCap,
    );
    if (HlsProxyService.instance.looksForAds(video.url)) {
      unawaited(HlsProxyService.instance.hasAds(video.url, video.headers));
    }
  }

  /// [replace] skips the stop, iOS may not give sound back in background
  Future<void> openMedia(
    VideoPrefs prefs, {
    Duration? from,
    bool play = true,
    bool replace = false,
  }) async {
    final opening = ++_openings;
    _overFrom = null;
    final start = _start = from ?? placeInFile;
    record.reached = _fromStart = false;
    var address = prefs.videoTrack!.id;
    openedThrough = null;
    final proxy = HlsProxyService.instance;
    final through = !isLocal && proxy.goesThrough(address);
    if (_looking = through || _mayHaveAds(address)) {
      final headers = prefs.headers ?? const <String, String>{};
      if (through) {
        openedThrough = (await proxy.wayTo(address, headers)).way;
      } else if (await proxy.hasAds(address, headers)) {
        openedThrough = await proxy.createUrl(address, headers);
      }
      if (!mounted || opening != _openings) return;
      address = openedThrough ?? address;
      _looking = false;
    }
    if (isIOS && play && !cast.active) {
      await NowPlaying.takeSound();
      if (!mounted || opening != _openings) return;
    }
    resetAudioFallbackState(resetRequestedLanguage: true);
    clearPlaybackFailure(opening: prefs.videoTrack!.id);
    final media = playbackMedia(
      address,
      isLocal: isLocal,
      httpHeaders: prefs.headers,
      // mpv seeks even to 0 and loads a stream's first part twice
      start: start > Duration.zero ? start : null,
    );
    final mpv = player.platform;
    await (replace && !cast.active && mpv is NativePlayer
        ? mpv.open(media, replace: true)
        : player.open(media, play: play && !cast.active));
    if (cast.active) unawaited(cast.reload(start));
    unawaited(_seekIfAtBeginning(start));
    unawaited(syncActiveAudioTrackFromMpv());
    unawaited(syncActiveSubtitleTrackFromMpv());
  }

  @override
  Future<void> openMediaFromTrackSelection(
    VideoPrefs prefs, {
    bool play = true,
  }) => openMedia(prefs, play: play);

  /// Some media ignore start. Seek only those, or streams load twice
  Future<void> _seekIfAtBeginning(Duration start) async {
    const beginning = Duration(seconds: 5), patience = Duration(seconds: 30);
    if (start <= beginning) return;
    try {
      await player.stream.duration
          .firstWhere((d) => d > Duration.zero)
          .timeout(patience);
      if (player.state.position >= beginning &&
          await player.stream.position.first.timeout(patience) >= beginning) {
        return;
      }
      if (mounted && start == _start) await player.seek(start);
    } catch (_) {}
  }

  final endsIn = ValueNotifier<int?>(null);

  Duration? _overFrom;

  void onPlayerPosition(Duration at) {
    if (_looking) return;
    if (_overFrom case final from? when at >= from) return;
    _overFrom = null;
    if (cast.active) return initializeDefaultSubtitleAndAudioTracks();
    _followPlace(at);
    final left = _followTo(at) - at;
    if (_fromStart &&
        player.state.playing &&
        at - _start >= const Duration(seconds: 1)) {
      notePlayed(at);
    }
    final wait = left * (1 / player.state.rate);
    endsIn.value = wait > Duration.zero && wait <= upNextWindow
        ? (wait.inMilliseconds / 1000).ceil()
        : null;
    _askAhead(left);
  }

  Duration _followTo(Duration at) {
    final looking = record.lookingFrom != null && !player.state.playing;
    return _fromStart && !looking
        ? followSkips(at)
        : total.value ?? Duration.zero;
  }

  void _followPlace(Duration at) {
    _fromStart =
        _fromStart ||
        at > Duration.zero && at >= _start - const Duration(seconds: 5);
    position.value = at;
    fileChapters.follow(at);
    followSleep();
    record.played(at, streamController);
    initializeDefaultSubtitleAndAudioTracks();
  }

  @override
  bool endEpisode() {
    if (!hasNextEpisode || !goesOn) return false;
    _overFrom = position.value;
    position.value = total.value ?? Duration.zero;
    unawaited(onCompleted(true));
    return true;
  }

  @override
  void skipSeek(Duration to) =>
      cast.active ? cast.seek(to) : unawaited(player.seek(to));

  bool get hasNextEpisode => streamController.hasNextEpisode;

  final stayOnEpisode = ValueNotifier(false);

  final seriesOver = ValueNotifier(false);

  bool get goesOn =>
      !stayOnEpisode.value &&
      !playerSleep.atAnEnd &&
      (playerSleep.goesPast || ref.read(autoPlayNextOf(sound: soundOnly)));

  Future<void> onCompleted(bool completed) async {
    if (!mounted) return;
    if (!completed) {
      if (_ended) rememberHeard();
      seriesOver.value = _ended = false;
      if (!offScreen && !cast.active && (!soundOnly || player.state.playing)) {
        record.watched.start();
      }
      return;
    }

    record.watched.stop();
    endsIn.value = null;
    final reported = total.value;
    final length = reported != null && reported > Duration.zero
        ? reported
        : player.state.duration;
    var ended = true;
    try {
      ended = await streamController.completeEpisode(
        length,
        reached: position.value,
        elapsedSeconds: record.watched.elapsed.inSeconds,
        soundOnly: soundOnly,
      );
    } catch (_) {}
    record.ended(position.value);
    if (!mounted) return;

    final hasNext = hasNextEpisode;
    final end = episodeEnd(
      ended: ended,
      hasNext: hasNext,
      goesOn: goesOn,
      completed: player.state.completed,
      tv: isTv,
    );
    switch (end) {
      case EpisodeEnd.brokeOff:
        // Only once, the seek can end at the end again
        if (playbackFailure.value == null && !isReloading) {
          // A finished file restarts at 0, which would be saved
          unawaited(player.seek(position.value));
          reportEarlyEnd(
            soundOnly
                ? context.l10n.file_ended_early
                : context.l10n.video_ended_early,
          );
        }
        return;
      case EpisodeEnd.next:
        _ended = true;
        if (_asking == 0) playOn();
        return;
      case EpisodeEnd.seriesOver || EpisodeEnd.stays:
        _ended = true;
        if (playerSleep.atAnEnd || playerSleep.goesPast && !hasNext) {
          playerSleep.fallAsleep();
        }
        seriesOver.value = end == EpisodeEnd.seriesOver;
        if (isTv || kept) {
          if (streamController.lockedNext case final locked?) {
            final (:title, :detail) = lockedNextInWords(
              context.l10n,
              locked.manga.value ?? episode.manga.value!,
              locked,
            );
            botToast(title, detail: detail);
          }
        }
        if (seriesOver.value) {
          widget.session.forget();
          if (kept) return widget.session.end();
        } else if (hasNext) {
          rememberHeard(next: streamController.getNextEpisode());
        }
    }

    final isFullScreen = ref.read(fullscreenProvider);
    if (!hasNext && isDesktop && isFullScreen) {
      DesktopWindow.app.isFullScreen = false;
      ref.read(fullscreenProvider.notifier).state = false;
      widget.desktopFullScreenPlayer.call(false);
    }
  }

  void rememberHeard({Chapter? next}) {}

  bool _ended = false;

  bool playOnInstead() {
    final failed = playbackFailure.value;
    if (failed != null && !player.state.playing && !nextFailed) {
      failed.retry();
      return true;
    }
    if (!player.state.completed) return false;
    if (fetchingFile.value || _asking > 0) return true;
    if (!_ended || !backgroundHasNext) return false;
    _ended = false;
    playOn();
    return true;
  }

  bool stopFetching() {
    if (!fetchingFile.value) return false;
    videosAhead.drop();
    fetchingFile.value = false;
    cast.unchanged();
    _ended = player.state.completed;
    return true;
  }

  @override
  bool get offScreen =>
      pip.active || kept || !WidgetsBinding.instance.framesEnabled;

  @override
  bool get stallExpected =>
      isTorrent && offScreen ||
      cast.active ||
      isLocal ||
      tempPosition.value != null;

  (Chapter, bool)? _episodeWhenBack;

  void playNextEpisode() => _goTo(streamController.getNextEpisode());
  void playPreviousEpisode() => _goTo(streamController.getPrevEpisode());

  void playOn() => _goTo(streamController.getNextEpisode(), fromStart: true);

  void _goTo(Chapter next, {bool fromStart = false}) {
    final away = offScreen || cast.active;
    final book =
        soundOnly && !widget.isTorrent && next.mangaId == episode.mangaId;
    if (!away && !book) {
      unawaited(pushToNewEpisode(context, next, fromStart: fromStart));
    } else if (widget.isTorrent) {
      _episodeWhenBack = (next, fromStart);
    } else {
      cast.changing();
      unawaited(_playHere(next, fromStart: fromStart));
    }
  }

  void goToEpisode(Chapter next) => _goTo(next);

  bool get backgroundHasNext =>
      hasNextEpisode && !(widget.isTorrent && offScreen);
  bool get backgroundHasPrevious =>
      streamController.hasPreviousEpisode && !(widget.isTorrent && offScreen);

  void backgroundBackInSight() {
    final waiting = _episodeWhenBack;
    if (waiting == null || kept) return;
    _episodeWhenBack = null;
    final (next, fromStart) = waiting;
    if (mounted && !stayOnEpisode.value) {
      pushToNewEpisode(context, next, fromStart: fromStart);
    }
  }

  Future<void> mpvPushToNewEpisode(BuildContext context, Chapter next) async =>
      _goTo(next);

  late final videosAhead = VideosAhead(ref);

  void _askAhead(Duration left) {
    final stale = videosAhead.stale && !fetchingFile.value;
    if (stale) videosAhead.askedForNext = false;
    final length = total.value ?? Duration.zero;
    if (videosAhead.askedForNext ||
        length <= Duration.zero ||
        !(cast.active ? cast.playing : player.state.playing) ||
        left > const Duration(minutes: 3) &&
            player.state.buffer < length - const Duration(seconds: 2) ||
        widget.isTorrent ||
        !goesOn) {
      return;
    }
    videosAhead.askedForNext = true;
    if (hasNextEpisode && (stale || !videosAhead.waiting)) {
      unawaited(
        videosAhead
            .ask(streamController.getNextEpisode())
            .read()
            .then(_lookAhead, onError: (Object _) {}),
      );
    }
  }

  /// Off screen no page can be built, and a new player closes PiP
  Future<void> _playHere(Chapter next, {required bool fromStart}) async {
    final wasInPip = pip.active;
    final ended = player.state.completed;
    if (!offScreen && !cast.active) unawaited(player.pause());
    playbackFailure.value = null;
    endsIn.value = null;
    fetchingFile.value = true;
    Object? problem;
    final task = beginIosBackgroundTask('Next episode');
    final source = videosAhead.ask(next);
    bool wanted() =>
        mounted &&
        !_leaving &&
        videosAhead.holds(next) &&
        (player.state.completed || !ended);
    try {
      final (videos, isLocal, torrents, _) = await source.read();
      if (!isLocal) heightCap = await mobileHeightCap();
      if (!wanted()) return;
      final closed =
          wasInPip && !pip.active && !WidgetsBinding.instance.framesEnabled;
      if (!closed && videos.isNotEmpty && torrents.isEmpty) {
        await _continueWith(
          next,
          videos,
          isLocal: isLocal,
          fromStart: fromStart,
        );
        return;
      }
      if (videos.isEmpty) {
        problem = localizedMessage((l10n) => l10n.video_list_empty);
      }
    } catch (error) {
      problem = error;
    } finally {
      if (mounted && (!videosAhead.waiting || videosAhead.holds(next))) {
        fetchingFile.value = false;
      }
      // iOS suspends an app that stays silent too long
      unawaited(
        player.stream.position
            .firstWhere((p) => p > Duration.zero)
            .timeout(const Duration(seconds: 25))
            .catchError((_) => Duration.zero)
            .whenComplete(() => task.then(endIosBackgroundTask)),
      );
    }
    if (!wanted()) return;
    final offline = problem != null && await hasNoConnection();
    if (!mounted || !wanted()) return;
    videosAhead.drop();
    cast.unchanged();
    final onScreen = !kept && WidgetsBinding.instance.framesEnabled;
    if (problem != null) {
      AppLogger.log('[player] the next file did not come: $problem');
      final said = offline
          ? localizedMessage((l10n) => l10n.no_internet)
          : failureInWords(problem);
      if (!onScreen) sayOnLockScreen(said);
      if (soundOnly || cast.active) {
        if (cast.active) botToast(said);
        _ended = ended;
        playbackFailure.value = (
          reason: '$problem',
          said: said,
          retry: _askNextAgain = () => _goTo(next, fromStart: fromStart),
          other: null,
          playOther: null,
        );
        return;
      }
    }
    if (onScreen) {
      unawaited(
        pushToNewEpisode(context, next, fromStart: fromStart, onItsPage: true),
      );
    } else {
      _episodeWhenBack = (next, fromStart);
    }
  }

  VoidCallback? _askNextAgain;

  bool get nextFailed =>
      _askNextAgain != null && playbackFailure.value?.retry == _askNextAgain;

  @override
  bool get failedOnline => nextFailed || super.failedOnline;

  @override
  void reopen() => nextFailed ? playbackFailure.value!.retry() : super.reopen();

  Future<void> _continueWith(
    Chapter next,
    List<vid.Video> nextVideos, {
    required bool isLocal,
    required bool fromStart,
  }) async {
    // Pause first, or the old position counts for the next episode
    await player.pause();
    if (!mounted || episode.id == next.id) return;
    saveProgress(history: true);
    streamController.keepAliveLink?.close();
    videosAhead.take();
    _episodeWhenBack = null;

    if (next.mangaId != episode.mangaId) {
      sourcePicks = SeriesPicks.ofSource(next.mangaId);
    }
    episode = next;
    videos = nextVideos;
    this.isLocal = isLocal;
    streamController = ref.read(
      animeStreamControllerProvider(episode: next).notifier,
    );
    widget.onEpisodeChanged(next);

    final handed = AnimePlayerSessionMixin.startsAt;
    AnimePlayerSessionMixin.startsAt = null;
    final start = handed?.$1 == next.id
        ? handed!.$2
        : fromStart
        ? Duration.zero
        : streamController.getCurrentPosition();
    cast.changing(to: start);
    position.value = start;
    _ended = false;
    sayOnLockScreen(null);
    total.value = null;
    endsIn.value = null;
    stayOnEpisode.value = false;
    record.restart();
    resetSkips();
    resetStall();
    resetReload();
    scrubPreview.close();
    serverQuality = null;
    fileChapters.clear();
    activeSubtitleTrack = null;
    activeAudioTrack = null;
    initSubtitleAndAudio = true;
    final quality = sourcePicks.quality;
    selectedVideo.value = firstPrefs;
    sourcePicks.quality = quality;
    setState(() {});
    AppLogger.log('[player] on to another file in the same player');

    await openMedia(selectedVideo.value!, from: start, replace: true);
    unawaited(PendingDownloadDeletions.flush(open: next));
    if (!mounted) return;
    // Must run after the player drops the old duration and tracks
    followSearches(again: true);
    unawaited(lookUpSkips());
    unawaited(discord?.showChapterDetails(ref, next));
    unawaited(downloadAhead(ref, next));
  }

  bool _leaving = false;
  bool videoTextureVisible = true;

  int _asking = 0;

  Future<void> pushToNewEpisode(
    BuildContext context,
    Chapter next, {
    bool fromStart = false,
    bool onItsPage = false,
  }) async {
    if (_leaving) return;
    _asking++;
    final bool came;
    try {
      came = await videosCome(
        context,
        next,
        open: (root, episode) => mounted
            ? _goTo(episode, fromStart: fromStart)
            : unawaited(pushMangaReaderView(context: root, chapter: episode)),
      );
    } finally {
      _asking--;
    }
    if (!came || _leaving || !context.mounted) return;
    if (!onItsPage && (offScreen || cast.active)) {
      _goTo(VideosAhead.handedTo(next.id!) ?? next, fromStart: fromStart);
      return VideosForPage.taken();
    }
    _leaving = true;
    AnimePlayerSessionMixin.startsOver = fromStart ? next.id : null;
    widget.desktopFullScreenPlayer.call(ref.read(fullscreenProvider));
    widget.onEpisodeReplacement();
    // Keep first, or disposing the controls resets the brightness
    ReaderChapterNavigation.markNavigatingToChapter();
    await _retireVideoTexture();
    if (!context.mounted) return ReaderChapterNavigation.reset();
    unawaited(pushReplacementMangaReaderView(context: context, chapter: next));
  }

  Future<void> _retireVideoTexture() async {
    if (!videoTextureVisible || !mounted) return;
    await retirePlaybackSurface(
      hideSurface: () {
        if (mounted) setState(() => videoTextureVisible = false);
      },
      waitForFrame: () => WidgetsBinding.instance.endOfFrame,
    );
  }

  bool get goesOnWithoutPage;

  void letGoOfPage() => _leaving = false;

  @override
  void openTitle() =>
      unawaited(goBackToDetail(toTitle: !isOpenedVideo(episode.manga.value)));

  Future<void> goBackToDetail({bool toTitle = false}) async {
    if (_leaving) return;
    _leaving = true;
    if (isDesktop && ref.read(fullscreenProvider)) {
      DesktopWindow.app.isFullScreen = false;
      ref.read(fullscreenProvider.notifier).state = false;
      widget.desktopFullScreenPlayer.call(false);
    }
    restoreSystemUI();
    if (!goesOnWithoutPage) await _retireVideoTexture();
    if (!mounted) return;
    forgetPlayerFullscreen();
    if (toTitle) {
      widget.session.leave();
      openTitlePage(context, episode.mangaId!);
    } else {
      Navigator.pop(context);
    }
  }

  @override
  bool get castHasPrevious =>
      streamController.hasPreviousEpisode || fileChapters.apply;
  @override
  bool get castHasNext => hasNextEpisode || fileChapters.has(next: true);
  @override
  bool castInChapters({required bool next}) => fileChapters.has(next: next);
  @override
  void castPrevious() {
    if (fileChapters.go(next: false)) return;
    if (streamController.hasPreviousEpisode) playPreviousEpisode();
  }

  @override
  void castNext() {
    if (fileChapters.go(next: true)) return;
    if (hasNextEpisode) playNextEpisode();
  }

  @override
  void castLeave() => unawaited(goBackToDetail());

  @override
  void castMoved(CastStatus status) {
    if (status.duration case final length? when length > Duration.zero) {
      total.value = length;
    }
    final paused = record.watched.isRunning && !status.playing;
    status.playing ? record.watched.start() : record.watched.stop();
    _followPlace(status.position);
    if (paused) saveProgressNow();
    _askAhead(_followTo(status.position) - status.position);
  }

  @override
  Future<void> castPauseHere() {
    _start = position.value;
    _fromStart = false;
    return super.castPauseHere();
  }

  @override
  void castReturned(Duration at, {required bool play}) {
    super.castReturned(at, play: play);
    (soundOnly ? play : !offScreen)
        ? record.watched.start()
        : record.watched.stop();
  }

  @override
  void castEpisodeOver() {
    position.value = total.value ?? position.value;
    unawaited(onCompleted(true));
  }

  void disposeEpisodes() {
    stayOnEpisode.dispose();
    seriesOver.dispose();
    endsIn.dispose();
  }
}
