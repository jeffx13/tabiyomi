import 'dart:async';
import 'dart:typed_data';

import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/speech_audio.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';
import 'package:mangayomi/services/now_playing.dart';

class SpeechLockScreen {
  SpeechLockScreen(this._tts, this._audio);

  final NovelTtsService _tts;
  final SpeechAudio _audio;

  ({
    String title,
    String? artist,
    String? artworkKey,
    Future<Uint8List?> Function()? artwork,
  })?
  _about;
  String? _artworkFor;
  Uint8List? _artwork;
  bool _resumeAfterInterruption = false;

  void describe({
    required String title,
    String? artist,
    String? artworkKey,
    Future<Uint8List?> Function()? artwork,
  }) {
    _about = (
      title: title,
      artist: artist,
      artworkKey: artworkKey,
      artwork: artwork,
    );
    show();
  }

  void show() {
    final state = _tts.state;
    if (state == TtsState.stopped) return NowPlaying.release(this);
    if (state == TtsState.playing) {
      _resumeAfterInterruption = false;
      NowPlaying.claim(this, _onCommand);
    }
    if (!NowPlaying.supported) return;
    final about = _about;
    final key = about?.artworkKey;
    if (key != _artworkFor) {
      _artworkFor = key;
      _artwork = null;
      final load = about?.artwork;
      if (load != null) {
        unawaited(
          load().then((bytes) {
            if (_artworkFor != key || bytes == null) return;
            _artwork = bytes;
            show();
          }, onError: (_) {}),
        );
      }
    }
    NowPlaying.update(
      this,
      title: about?.title ?? '',
      artist: about?.artist,
      position: Duration.zero,
      rate: state == TtsState.playing ? 1 : 0,
      artworkKey: key,
      artwork: _artwork,
      commands: const {'play', 'pause', 'toggle', 'skip', 'next', 'previous'},
      skip: _tts.skipAmount,
    );
  }

  void _onCommand(NowPlayingCommand command, double? value) {
    switch (command) {
      case NowPlayingCommand.play:
        _tts.resume();
      case NowPlayingCommand.pause:
        _resumeAfterInterruption = false;
        _tts.pause();
      case NowPlayingCommand.toggle:
        _tts.toggle();
      case NowPlayingCommand.next:
        _tts.skipNext();
      case NowPlayingCommand.previous:
        _tts.skipPrevious();
      case NowPlayingCommand.interrupted:
        // A second interruption can find it already paused
        _resumeAfterInterruption |= _tts.state == TtsState.playing;
        if (_resumeAfterInterruption) NowPlaying.waitForOther(this);
        _tts.pause(hold: false);
        _audio.keep();
      case NowPlayingCommand.resume:
        if (_resumeAfterInterruption) _tts.resume();
        _resumeAfterInterruption = false;
      case NowPlayingCommand.routeLost:
        _resumeAfterInterruption = false;
        _tts.pause(hold: false);
      case NowPlayingCommand.interruptionEnded:
        _resumeAfterInterruption = false;
        _audio.releaseLater();
      case NowPlayingCommand.replaced:
        _resumeAfterInterruption = false;
        _tts.pause(hold: false);
        // Releasing later takes the sound from a playing video
        _audio.releaseLater(Duration.zero);
      case NowPlayingCommand.skipForward || NowPlayingCommand.skipBackward:
        _resumeAfterInterruption = false;
        final by = value == null
            ? _tts.skipAmount
            : Duration(milliseconds: (value * 1000).round());
        _tts.skipBy(command == NowPlayingCommand.skipForward ? by : -by);
      case NowPlayingCommand.seek:
        _resumeAfterInterruption = false;
    }
  }
}
