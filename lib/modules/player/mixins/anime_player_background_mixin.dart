import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/cast/casting.dart';
import 'package:mangayomi/modules/player/lines/player_lines.dart';
import 'package:mangayomi/modules/player/utils/file_chapters.dart';
import 'package:mangayomi/modules/player/utils/player_sleep.dart';
import 'package:mangayomi/modules/player/utils/seek_clamp.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/modules/widgets/sleep_panel.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/providers/security_state_provider.dart';
import 'package:mangayomi/providers/show_info_provider.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/services/now_playing.dart';
import 'package:mangayomi/utils/chapter_marks.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:media_kit/media_kit.dart';

bool? isSoundOnly(Tracks tracks) {
  bool real(String id) => id != 'auto' && id != 'no';
  final video = tracks.video.where((t) => real(t.id));
  if (video.isEmpty && !tracks.audio.any((t) => real(t.id))) return null;
  return video.every((t) => t.albumart == true || t.image == true);
}

bool? isSoundAddress(String address, {required bool isLocal}) {
  final path = isLocal ? address : Uri.tryParse(address)?.path ?? address;
  if (isAudioFile(path) || path.toLowerCase().endsWith('.wav')) return true;
  return isLocal || isVideoFile(path) ? false : null;
}

bool? saidToBeSound(
  Chapter episode, {
  required String? address,
  required bool isLocal,
}) => switch (address == null
    ? null
    : isSoundAddress(address, isLocal: isLocal)) {
  true => true,
  final named =>
    SeriesPicks.of(episode.mangaId).sound ??
        SeriesPicks.soundFrom(episode.manga.value?.sourceId) ??
        (episode.manga.value?.sourceId == null ? named : null),
};

mixin AnimePlayerBackgroundMixin<T extends riv.ConsumerStatefulWidget>
    on riv.ConsumerState<T> {
  Player get backgroundPlayer;
  Chapter get backgroundEpisode;
  bool get backgroundHasNext;
  bool get backgroundHasPrevious;
  bool get backgroundInPip;
  bool get backgroundSoundOnly;
  set pausedWhileCovered(bool covered);

  RemotePlayback? get backgroundRemote;
  Stopwatch get backgroundWatchStopwatch;
  ChapterSteps get fileChapters;
  void playNextEpisode();
  void playPreviousEpisode();

  bool stopFetching();
  void saveProgressNow({bool history = false});
  void sleepAgain();

  void backgroundReplaced();

  void backgroundBackInSight();

  String? get backgroundTrouble => null;
  Listenable? get backgroundTroubles => null;

  bool _pausedOnLeave = false;

  VideoTrack? _videoWhileAway;

  bool _resumeAfterInterruption = false;
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _saveTimer;

  (DateTime, Duration)? _stood;
  Uint8List? _artwork;

  String? _notice;
  Duration _pushedPosition = Duration.zero;
  DateTime _pushedAt = DateTime(0);
  double _pushedRate = 0;

  DateTime? _pushedStop;

  Duration _pushedStart = Duration.zero;

  /// Control Center and the app switcher only make the app inactive
  bool get _away => !WidgetsBinding.instance.framesEnabled;

  bool get _soundsAway =>
      backgroundInPip ||
      backgroundSoundOnly ||
      _videoWhileAway != null ||
      NowPlaying.supported && ref.read(keepAudioInBackgroundStateProvider);

  void handleAppLifecycle(AppLifecycleState state) {
    AppLogger.log('[player] app ${state.name}');
    _pushNowPlaying();
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      saveProgressNow(history: true);
      if (backgroundRemote != null) return;
      Future.delayed(const Duration(seconds: 1), () {
        if (!mounted || backgroundInPip || !_away) return;
        final player = backgroundPlayer;
        if (player.state.playing && _soundsAway) {
          _goSoundOnly();
          return;
        }
        backgroundWatchStopwatch.stop();
        if (player.state.playing) {
          _pausedOnLeave = true;
          player.pause();
        }
      });
      return;
    }
    if (!_away) unawaited(_bringVideoBack());
    if (state == AppLifecycleState.resumed) _onBackInSight();
  }

  void _onBackInSight() {
    if (_away || ref.read(appLockedProvider)) return;
    if (!backgroundSoundOnly || backgroundPlayer.state.playing) {
      backgroundWatchStopwatch.start();
    }
    if (_pausedOnLeave) {
      _pausedOnLeave = false;
      backgroundPlayer.play();
    }
    backgroundBackInSight();
  }

  void _goSoundOnly() {
    if (_videoWhileAway != null || backgroundSoundOnly) return;
    final player = backgroundPlayer;
    _videoWhileAway = player.state.track.video;
    unawaited(player.setVideoTrack(VideoTrack.no()));
    AppLogger.log('[player] away: sound only');
  }

  Future<void> _bringVideoBack() async {
    final video = _videoWhileAway;
    if (video == null) return;
    _videoWhileAway = null;
    final player = backgroundPlayer;
    await player.setVideoTrack(video);
    // Seek to the audio position, not mpv's read-ahead position
    await player.seek(player.state.position);
    AppLogger.log('[player] back: video on');
  }

  void _playFromOutside() {
    if (_away && !backgroundInPip) _goSoundOnly();
    _pausedOnLeave = false;
    backgroundPlayer.play();
  }

  bool _saidTrouble = false;

  void _onTrouble() {
    final why = backgroundTrouble;
    if (why != null && _away) {
      sayOnLockScreen(why);
      _saidTrouble = true;
    } else if (why == null && _saidTrouble) {
      sayOnLockScreen(null);
    }
  }

  void sayOnLockScreen(String? notice) {
    _saidTrouble = false;
    _notice = notice;
    _pushNowPlaying();
  }

  void _onPlayingAgain() {
    _resumeAfterInterruption = false;
    final stood = _stood;
    _stood = null;
    if (_notice != null) sayOnLockScreen(null);
    if (backgroundRemote != null) return;
    sleepAgain();
    if (stood == null || !backgroundSoundOnly) return;
    final (since, at) = stood;
    final player = backgroundPlayer;
    if (playerClock().difference(since) > const Duration(minutes: 1) &&
        (player.state.position - at).abs() < const Duration(seconds: 1)) {
      unawaited(player.seekClamped(const Duration(seconds: -3)));
    }
  }

  void startBackground() {
    _saveTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      final remote = backgroundRemote;
      if (!(remote?.playing ?? backgroundPlayer.state.playing)) return;
      if (remote != null) sleepAgain();
      saveProgressNow();
    });
    final stream = backgroundPlayer.stream;
    _subs.add(
      stream.playing.listen((playing) {
        if (backgroundSoundOnly && backgroundRemote == null) {
          final watch = backgroundWatchStopwatch;
          playing ? watch.start() : watch.stop();
        }
        if (playing) return _onPlayingAgain();
        saveProgressNow();
        _stood = (playerClock(), backgroundPlayer.state.position);
      }),
    );
    ref.listenManual(appLockedProvider, (_, locked) {
      if (!locked) _onBackInSight();
    });
    NowPlaying.claim(this, _onNowPlayingCommand, video: true);
    if (!NowPlaying.supported) return;
    backgroundTroubles?.addListener(_onTrouble);
    if (backgroundEpisode.mangaId case final id?) {
      ref.listenManual(episodeMatchProvider(id), (_, _) => _pushNowPlaying());
    }
    _subs.addAll([
      stream.playing.listen((_) => _pushNowPlaying()),
      stream.rate.listen((_) => _pushNowPlaying()),
      stream.duration.listen((_) => _pushNowPlaying()),
      // mpv has set up iOS's audio session for video by now
      stream.audioParams.listen((_) => _pushNowPlaying()),
      stream.position.listen(_onPosition),
    ]);
    fileChapters.changes.addListener(_pushNowPlaying);
    playerSleep.addListener(_onSleep);
    _pushNowPlaying();
    unawaited(_loadArtwork());
  }

  /// Stopping between files lets other apps' audio start
  void stopBackground({bool toNextVideo = false}) {
    _saveTimer?.cancel();
    fileChapters.changes.removeListener(_pushNowPlaying);
    backgroundTroubles?.removeListener(_onTrouble);
    playerSleep.removeListener(_onSleep);
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
    NowPlaying.release(this, toNextVideo: toNextVideo);
  }

  void remoteMoved() {
    final remote = backgroundRemote;
    if (remote == null || (remote.playing ? remote.rate : 0.0) != _pushedRate) {
      _pushNowPlaying();
    } else {
      _onPosition(remote.position);
    }
  }

  /// mpv may report a chapter before the position is in it
  void _onPosition(Duration position) {
    final expected =
        _pushedPosition + DateTime.now().difference(_pushedAt) * _pushedRate;
    final chapterStart = fileChapters.spanAt(position, Duration.zero)?.$1;
    final jumped = (position - expected).inMilliseconds.abs() > 1500;
    // Nothing else saves a seek made while paused in the background
    if (jumped &&
        _away &&
        !(backgroundRemote?.playing ?? backgroundPlayer.state.playing)) {
      saveProgressNow();
    }
    if (jumped || (chapterStart ?? Duration.zero) != _pushedStart) {
      _pushNowPlaying();
    }
  }

  void soundOnlyKnown() => _pushNowPlaying();

  void _onSleep() {
    if (_pushedRate > 0 && playerSleep.stopsAt != _pushedStop) {
      _pushNowPlaying();
    }
  }

  void _pushNowPlaying() {
    if (!mounted) return;
    final state = backgroundPlayer.state;
    final remote = backgroundRemote;
    final rate = remote != null
        ? (remote.playing ? remote.rate : 0.0)
        : (state.playing ? state.rate : 0.0);
    final position = remote?.position ?? state.position;
    final duration = remote?.duration ?? state.duration;
    _pushedPosition = position;
    _pushedAt = DateTime.now();
    _pushedRate = rate;
    final stop = _pushedStop = rate > 0 ? playerSleep.stopsAt : null;
    final episode = backgroundEpisode;
    final marks = fileChapters.chapters;
    final at = marks.isEmpty ? null : chapterAt(marks, position);
    final (start, end) = at == null
        ? (Duration.zero, duration)
        : chapterSpan(marks, at, duration);
    _pushedStart = start;
    final chapter = at == null
        ? ''
        : localizedMessage((l10n) => chapterName(l10n, marks, at));
    NowPlaying.update(
      this,
      title: chapter.isEmpty ? _nowPlayingTitle(episode) : chapter,
      notice: _notice,
      artist: withStop(episode.manga.value?.name, stop),
      duration: end > start ? end - start : null,
      position: position - start,
      rate: rate,
      artworkKey: 'title-${episode.mangaId}',
      artwork: _artwork,
      sound: backgroundSoundOnly,
      remote: remote != null,
      commands: {
        'play',
        'pause',
        'toggle',
        'skip',
        'seek',
        if (backgroundHasNext || fileChapters.has(next: true)) 'next',
        if (backgroundHasPrevious || fileChapters.apply) 'previous',
      },
      skip: Duration(
        seconds: ref.read(defaultDoubleTapToSkipLengthStateProvider),
      ),
    );
  }

  String _nowPlayingTitle(Chapter episode) {
    final manga = episode.manga.value;
    final id = manga?.id;
    if (id == null) return episode.name ?? '';
    return localizedMessage(
      (l10n) => chapterDisplayName(
        episode,
        manga!,
        l10n,
        byNumber: ref.read(chapterNumberDisplayProvider).contains(id),
        web: ref.read(episodeMatchProvider(id))?.byChapter[episode.id],
      ),
    );
  }

  Future<void> _loadArtwork() async {
    final manga = backgroundEpisode.manga.value;
    if (manga == null) return;
    final bytes = await NowPlaying.coverOf(
      manga,
      headers: manga.isLocalArchive == true
          ? null
          : ref.read(
              headersProvider(
                source: manga.source!,
                lang: manga.lang!,
                sourceId: manga.sourceId,
              ),
            ),
    );
    if (!mounted || bytes == null) return;
    _artwork = bytes;
    _pushNowPlaying();
  }

  void _stayPaused() {
    _resumeAfterInterruption = _pausedOnLeave = pausedWhileCovered = false;
    PlayerLines.of(backgroundPlayer)?.stayPaused();
  }

  void _onNowPlayingCommand(NowPlayingCommand command, double? value) {
    if (!mounted) return;
    if (command == NowPlayingCommand.replaced) return backgroundReplaced();
    final player = backgroundPlayer;
    Duration seconds(double s) => Duration(milliseconds: (s * 1000).round());
    Duration skip() => seconds(
      value ?? ref.read(defaultDoubleTapToSkipLengthStateProvider).toDouble(),
    );
    if (backgroundRemote case final remote?) {
      switch (command) {
        case NowPlayingCommand.play:
          remote.play();
        case NowPlayingCommand.pause:
          remote.pause();
        case NowPlayingCommand.toggle:
          remote.toggle();
        case NowPlayingCommand.skipForward:
          remote.skip(skip());
        case NowPlayingCommand.skipBackward:
          remote.skip(-skip());
        case NowPlayingCommand.seek:
          if (value != null) {
            remote.seek(_pushedStart + seconds(value));
          }
        case NowPlayingCommand.next:
          if (fileChapters.go(next: true)) return;
          if (backgroundHasNext) playNextEpisode();
        case NowPlayingCommand.previous:
          if (fileChapters.go(next: false)) return;
          if (backgroundHasPrevious) playPreviousEpisode();
        default:
      }
      return;
    }
    switch (command) {
      case NowPlayingCommand.play:
        _playFromOutside();
      // Removing AirPods also sends this, so don't resume on return
      case NowPlayingCommand.pause:
        _stayPaused();
        stopFetching();
        player.pause();
      case NowPlayingCommand.toggle:
        player.state.playing ? player.pause() : _playFromOutside();
      case NowPlayingCommand.skipForward:
        player.seekClamped(skip());
      case NowPlayingCommand.skipBackward:
        player.seekClamped(-skip());
      case NowPlayingCommand.seek:
        if (value != null) {
          player.seek(_pushedStart + seconds(value));
        }
      case NowPlayingCommand.next || NowPlayingCommand.previous:
        final next = command == NowPlayingCommand.next;
        if (fileChapters.go(next: next)) return;
        if (!(next ? backgroundHasNext : backgroundHasPrevious)) return;
        if (_away && !backgroundInPip) _goSoundOnly();
        _pausedOnLeave = false;
        next ? playNextEpisode() : playPreviousEpisode();
      case NowPlayingCommand.replaced:
        break;
      case NowPlayingCommand.interrupted:
        // A second interruption can arrive before the first ends
        if (stopFetching() || player.state.playing) {
          _resumeAfterInterruption = true;
        }
        if (_resumeAfterInterruption) NowPlaying.waitForOther(this);
        if (player.state.playing) player.pause();
      case NowPlayingCommand.resume:
        if (_resumeAfterInterruption) {
          if (_away && !_soundsAway) {
            _pausedOnLeave = true;
          } else {
            _playFromOutside();
          }
        }
        _resumeAfterInterruption = false;
      case NowPlayingCommand.interruptionEnded:
        _stayPaused();
      case NowPlayingCommand.routeLost:
        _stayPaused();
        stopFetching();
        if (player.state.playing) player.pause();
    }
  }
}
