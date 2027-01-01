import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/player/mixins/anime_track_selection_mixin.dart';
import 'package:mangayomi/modules/player/utils/audio_track_fallback.dart';
import 'package:mangayomi/modules/player/utils/audio_track_label.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/player/utils/server_choice.dart';
import 'package:mangayomi/modules/player/utils/video_prefs.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/services/get_video_list.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:media_kit/media_kit.dart';

typedef PlaybackFailure = ({
  String reason,
  String? said,
  VoidCallback retry,
  String? other,
  VoidCallback? playOther,
});

mixin AnimePlaybackFailureMixin<T extends riv.ConsumerStatefulWidget>
    on AnimeTrackSelectionMixin<T> {
  final Set<String> _failedAudioTrackKeys = {};
  final Set<String> _failedAudioCodecs = {};
  String? _requestedAudioLanguage;
  bool _audioFallbackInProgress = false;
  bool _audioFallbackErrorQueued = false;
  String? _playbackErrorCause;

  bool _hasPlayed = false;

  Duration? _reloadedAt;

  bool _reloading = false;

  bool _failedWhileWatched = false;

  bool get isReloading => _reloading;

  @mustCallSuper
  void notePlayed(Duration position) {
    _hasPlayed = true;
    if (_reloadedAt case final at?
        when position > at + const Duration(seconds: 30)) {
      _reloadedAt = null;
    }
  }

  void resetReload() => _reloadedAt = null;

  Future<bool> hasNoConnection() async {
    try {
      final connections = await Connectivity().checkConnectivity();
      return connections.contains(ConnectivityResult.none);
    } catch (_) {
      return false;
    }
  }

  String? get openedThrough;

  @protected
  Future<({String? way, String? refused})> wayTo(VideoPrefs prefs) =>
      HlsProxyService.instance.wayTo(
        prefs.videoTrack!.id,
        prefs.headers ?? const {},
      );

  final Set<String> _failedVideoUrls = {};

  bool pausedWhileCovered = false;

  int get heightCap;

  bool get isTorrent;

  bool get switchesServers =>
      (settingsRepository.currentOrNull?.autoServer ?? false) &&
      !isLocal &&
      !isTorrent;

  final Set<String> leftServers = {};

  bool goOnByItself(String? current) {
    if (!switchesServers) return false;
    if (current != null) leftServers.add(serverOf(current));
    final next = otherServer(
      videos,
      current,
      stalled: leftServers,
      failed: _failedVideoUrls,
    );
    if (next == null) return false;
    final within = videoWithin(
      [
        for (final video in videos)
          if (!leftServers.contains(serverOf(video.quality)) &&
              !_failedVideoUrls.contains(video.url))
            video,
      ],
      next,
      heightCap,
    );
    botToast(context.l10n.player_trying_server(within.quality), second: 4);
    playServer(within, play: player.state.playing || _failedWhileWatched);
    return true;
  }

  Set<String> get failedVideoUrls => _failedVideoUrls;

  String? serverQuality;

  final ValueNotifier<PlaybackFailure?> playbackFailure = ValueNotifier(null);

  @override
  Future<void> setAudioTrack(AudioTrack track) {
    resetAudioFallbackState();
    _requestedAudioLanguage = track.language ?? preferredAudioLanguage();
    return super.setAudioTrack(track);
  }

  List<AudioTrack> _audioTracksForFallback() {
    final tracks = player.state.tracks.audio.toList();
    for (final sourceTrack in firstVideo.audios ?? const <vid.Track>[]) {
      final file = sourceTrack.file;
      if (file == null || file.isEmpty) continue;
      tracks.add(
        AudioTrack.uri(
          file,
          title: sourceTrack.label,
          language: sourceTrack.label,
        ),
      );
    }
    return tracks;
  }

  void resetAudioFallbackState({bool resetRequestedLanguage = false}) {
    _failedAudioTrackKeys.clear();
    _failedAudioCodecs.clear();
    _audioFallbackErrorQueued = false;
    if (resetRequestedLanguage) _requestedAudioLanguage = null;
  }

  Future<String?> _nativePreferredAudioLanguage() async {
    final platform = player.platform;
    if (platform is! NativePlayer) return null;
    final alang = await nativeProperty(platform, 'alang');
    for (final language in alang?.split(',') ?? const <String>[]) {
      final value = language.trim();
      if (value.isNotEmpty && value != 'auto') return value;
    }
    return null;
  }

  bool _isVideoDecoderError(String? codec, AudioTrack activeAudio) {
    final normalized = codec?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return false;
    if (activeAudio.codec?.trim().toLowerCase() == normalized) return false;
    final hasAudioCodec = player.state.tracks.audio.any(
      (track) => track.codec?.trim().toLowerCase() == normalized,
    );
    final hasVideoCodec = player.state.tracks.video.any(
      (track) => track.codec?.trim().toLowerCase() == normalized,
    );
    return hasVideoCodec && !hasAudioCodec;
  }

  void reportPlaybackError(String error) {
    final message = error.trim();
    if (message.isEmpty) return;
    if (!isAudioDecoderInitializationError(message)) {
      // These mpv errors don't mean the video failed
      if (!message.startsWith('Failed to open') &&
          !message.startsWith('Can not open external file')) {
        _playbackErrorCause = message;
      }
      return;
    }
    if (_audioFallbackInProgress) {
      _audioFallbackErrorQueued = true;
      return;
    }
    unawaited(_recoverFromAudioDecoderError(message));
  }

  Future<void> _recoverFromAudioDecoderError(String message) async {
    _audioFallbackInProgress = true;
    try {
      final failedTrack = await readAudioTrack();
      final failedCodec = audioDecoderCodecFromError(message);
      if (_isVideoDecoderError(failedCodec, failedTrack)) return;

      _failedAudioTrackKeys.add(audioTrackFallbackKey(failedTrack));
      if (failedCodec != null) {
        _failedAudioCodecs.add(failedCodec.toLowerCase());
      }
      final requestedLanguage =
          failedTrack.language ??
          _requestedAudioLanguage ??
          preferredAudioLanguage() ??
          await _nativePreferredAudioLanguage();
      final candidates = audioTrackFallbackCandidates(
        failedTrack: failedTrack,
        availableTracks: _audioTracksForFallback(),
        requestedLanguage: requestedLanguage,
        failedTrackKeys: _failedAudioTrackKeys,
        failedCodecs: _failedAudioCodecs,
      );
      if (candidates.isEmpty) return;

      final fallback = candidates.first;
      _requestedAudioLanguage = requestedLanguage;
      AppLogger.log(
        'Audio decoder failed for ${audioTrackLabel(failedTrack)}; '
        'trying ${audioTrackLabel(fallback)}.',
        logLevel: LogLevel.warning,
      );
      await player.setAudioTrack(fallback);
    } catch (error, stackTrace) {
      AppLogger.log(
        'Audio track fallback failed: $error\n$stackTrace',
        logLevel: LogLevel.error,
      );
    } finally {
      _audioFallbackInProgress = false;
      if (_audioFallbackErrorQueued) {
        _audioFallbackErrorQueued = false;
        unawaited(_recoverFromAudioDecoderError(message));
      }
    }
  }

  void reportPlaybackFailure(String mpvError) {
    final failed = selectedVideo.value;
    final track = failed?.videoTrack;
    if (!mounted || failed == null || track == null || _reloading) return;
    final cause = _playbackErrorCause ?? mpvError;
    final reason = (track.title ?? '').isEmpty
        ? cause
        : '$cause (${track.title})';
    AppLogger.log('Playback failed: $reason', logLevel: LogLevel.error);
    _failedWhileWatched = player.state.playing || player.state.completed;
    if (!_hasPlayed && !isLocal && !isTorrent && openedThrough == null) {
      _reloading = true;
      unawaited(_goThrough(failed, reason));
      return;
    }
    if (_hasPlayed && _reloadedAt == null && !isLocal) {
      _reloading = true;
      unawaited(_reloadFailed(failed, reason));
      return;
    }
    _showFailure(failed, reason);
  }

  bool reloadStalled({required VoidCallback orElse}) {
    final stalled = selectedVideo.value;
    if (stalled?.videoTrack == null || _reloading || _reloadedAt != null) {
      return false;
    }
    AppLogger.log('Playback stands still', logLevel: LogLevel.warning);
    unawaited(_reloadStalled(stalled!, orElse));
    return true;
  }

  Future<void> _reloadStalled(VideoPrefs stalled, VoidCallback orElse) async {
    _reloading = true;
    _reloadedAt = player.state.position;
    var paused = false;
    final pauses = player.stream.playing.listen((plays) {
      paused = !plays && !player.state.completed;
    });
    final (videos, error) = await _askAgain();
    final at = player.state.position;
    await Future<void>.delayed(const Duration(seconds: 1));
    unawaited(pauses.cancel());
    if (!mounted || !_reloading || selectedVideo.value != stalled) return;
    _reloading = false;
    final goesOn = player.state.position > at;
    if (!goesOn && videos.isNotEmpty) {
      return _openAgain(stalled, videos, play: !paused);
    }
    _reloadedAt = null;
    if (goesOn) return;
    if (player.state.playing || paused) return orElse();
    _showFailure(stalled, '${error ?? context.l10n.video_list_empty}');
  }

  Future<void> _goThrough(VideoPrefs failed, String reason) async {
    final (:way, :refused) = await wayTo(failed);
    if (!mounted || !_reloading || selectedVideo.value != failed) return;
    if (way != null) return _playInstead(failed, play: _failedWhileWatched);
    _reloading = false;
    _showFailure(failed, refused == null ? reason : '$reason · $refused');
  }

  Future<void> _reloadFailed(VideoPrefs failed, String reason) async {
    _reloadedAt = player.state.position;
    if (!await hasNoConnection() && mounted) {
      await _retry(failed, play: _failedWhileWatched);
    }
    if (mounted && _reloading) {
      _reloading = false;
      _showFailure(failed, reason);
    }
  }

  void _showFailure(VideoPrefs failed, String reason) {
    final track = failed.videoTrack!;
    _failedVideoUrls.add(track.id);
    if (switchesServers) {
      unawaited(_switchOrShow(failed, reason));
    } else {
      _show(failed, reason);
    }
  }

  Future<void> _switchOrShow(VideoPrefs failed, String reason) async {
    final offline = await hasNoConnection();
    if (!mounted || selectedVideo.value != failed) return;
    if (offline || !goOnByItself(failed.videoTrack!.title)) {
      _show(failed, reason);
    }
  }

  void _show(VideoPrefs failed, String reason) {
    final track = failed.videoTrack!;
    final next = isLocal
        ? null
        : otherServer(videos, track.title, failed: _failedVideoUrls) ??
              videos
                  .where((v) => !_failedVideoUrls.contains(v.url))
                  .firstOrNull;
    playbackFailure.value = (
      reason: reason,
      said: null,
      retry: () => _retry(failed),
      other: next?.quality,
      playOther: next == null ? null : () => playServer(next),
    );
  }

  void reportEarlyEnd(String reason) {
    _playbackErrorCause = null;
    reportPlaybackFailure(reason);
  }

  void clearPlaybackFailure({String? opening}) {
    _playbackErrorCause = null;
    if (opening != null) _hasPlayed = _reloading = false;
    _failedVideoUrls.remove(opening);
    playbackFailure.value = null;
  }

  VideoPrefs _prefsOf(vid.Video video) => VideoPrefs(
    videoTrack: VideoTrack(video.url, video.quality, video.quality),
    headers: video.headers,
    isLocal: false,
  );

  Future<void> _retry(VideoPrefs failed, {bool play = true}) async {
    if (isLocal) return _playInstead(failed);
    clearPlaybackFailure();
    final (videos, error) = await _askAgain();
    if (!mounted || selectedVideo.value != failed) return;
    if (videos.isEmpty) {
      _reloading = false;
      return _showFailure(failed, '${error ?? context.l10n.video_list_empty}');
    }
    _openAgain(failed, videos, play: play);
  }

  Future<(List<vid.Video>, Object?)> _askAgain() async {
    try {
      final (videos, _, _, _) = await ref.refresh(
        getVideoListProvider(episode: episode).future,
      );
      return (videos, null);
    } catch (e) {
      return (const <vid.Video>[], e);
    }
  }

  void _openAgain(
    VideoPrefs before,
    List<vid.Video> videos, {
    required bool play,
  }) {
    this.videos = videos;
    final video = videoOfQuality(videos, before.videoTrack?.title);
    _playInstead(_prefsOf(video), video: video, play: play);
  }

  void reopen() {
    final prefs = selectedVideo.value;
    if (prefs == null) return;
    _playInstead(
      prefs,
      play: playbackFailure.value == null
          ? player.state.playing
          : _failedWhileWatched,
    );
  }

  Future<void> loadAgain() => _retry(selectedVideo.value!);

  void playServer(vid.Video video, {bool play = true}) {
    sourcePicks.heldServer = serverOf(video.quality);
    _playInstead(_prefsOf(video), video: video, play: play);
  }

  void _handOverTracks(vid.Video video) {
    final subtitle = activeSubtitleTrack;
    if (subtitle != null && subtitle.id != 'no') {
      final own = video.subtitles
          ?.where((t) => t.label == subtitle.title)
          .firstOrNull;
      activeSubtitleTrack = own != null
          ? sourceSubtitle(own)
          : (subtitle.uri || subtitle.data ? subtitle : null);
    }
    if (activeAudioTrack?.id != 'no') activeAudioTrack = null;
  }

  /// Don't stop a local file, the position drops to 0 and is saved
  void switchVideo(VideoPrefs quality) {
    selectedVideo.value = quality;
    serverQuality = null;
    sourcePicks.heldServer = null;
    if (quality.isLocal && isLocal) {
      player.setVideoTrack(quality.videoTrack!);
    } else {
      final play =
          player.state.playing ||
          pausedWhileCovered ||
          playbackFailure.value != null;
      final video = videos
          .where((v) => v.url == quality.videoTrack?.id)
          .firstOrNull;
      if (video != null) _handOverTracks(video);
      player.stop();
      openMediaFromTrackSelection(quality, play: play);
    }
    initSubtitleAndAudio = true;
  }

  void _playInstead(VideoPrefs prefs, {vid.Video? video, bool play = true}) {
    if (!mounted) return;
    _reloading = false;
    if (video != null) _handOverTracks(video);
    final kept = sourcePicks.quality;
    selectedVideo.value = prefs;
    serverQuality = video?.quality ?? serverQuality;
    sourcePicks.quality = kept;
    player.stop();
    openMediaFromTrackSelection(prefs, play: play);
    initSubtitleAndAudio = true;
  }
}
