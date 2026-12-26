import 'dart:async';

import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/now_playing.dart';

class SpeechAudio {
  SpeechAudio(this._quiet);

  final Future<bool> Function() _quiet;

  static const _hold = Duration(seconds: 30);

  bool _ours = false;
  Timer? _release;

  Future<void> claim() async {
    keep();
    if (_ours) return;
    _ours = true;
    await NowPlaying.spokenAudio(true);
  }

  Future<void> release() async {
    _ours = false;
    await NowPlaying.spokenAudio(false);
  }

  void keep() => _release?.cancel();

  void doubt() => _ours = false;

  void releaseLater([Duration after = _hold]) {
    keep();
    _release = Timer(after, () async {
      if (await _quiet()) await release();
    });
  }
}

class SpeechGrace {
  Future<String?>? _task;

  void hold() => _task ??= beginIosBackgroundTask('read aloud');

  void letGo() {
    final task = _task;
    _task = null;
    if (task != null) unawaited(task.then(endIosBackgroundTask));
  }
}
