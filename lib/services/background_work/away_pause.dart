import 'dart:async';

import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/now_playing.dart';

/// iOS suspends about 30 s after leaving the screen or after playback stops
class AwayPause {
  AwayPause({required this.pause, required this.resume});

  final void Function() pause;
  final void Function() resume;
  Timer? _timer;
  bool _away = false;
  bool _paused = false;

  void leave() {
    if (_away) return;
    _away = true;
    NowPlaying.playing.addListener(_check);
    _check();
  }

  void recheck() {
    if (_away) _check();
  }

  void pauseNow() {
    if (!_away || NowPlaying.playing.value) return;
    _timer?.cancel();
    _paused = true;
    pause();
  }

  void comeBack() {
    NowPlaying.playing.removeListener(_check);
    _away = false;
    _timer?.cancel();
    _goOn();
  }

  void dispose() {
    NowPlaying.playing.removeListener(_check);
    _timer?.cancel();
  }

  void _check() {
    _timer?.cancel();
    if (NowPlaying.playing.value) return _goOn();
    BackgroundWork.renewIosTask();
    _timer = Timer(const Duration(seconds: 20), () {
      _paused = true;
      pause();
    });
  }

  void _goOn() {
    if (!_paused) return;
    _paused = false;
    resume();
  }
}
