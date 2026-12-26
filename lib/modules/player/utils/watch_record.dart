import 'package:mangayomi/modules/player/providers/anime_player_controller_provider.dart';

/// Saving an old position again would override another device's
class WatchRecord {
  final Stopwatch watched = Stopwatch();

  /// Position 0 before playback is from a reload or failed open
  bool reached = false;

  Duration? lookingFrom;
  static const _lookedFor = Duration(minutes: 1);

  bool _played = false;

  Duration? _saved, _told;

  void played(Duration position, AnimeStreamController controller) {
    if (position <= Duration.zero) return;
    reached = true;
    if (lookingFrom case final from?) {
      if ((position - from).abs() < _lookedFor) return;
      lookingFrom = null;
    }
    if (!_played) {
      _played = true;
      controller.setHistoryUpdate();
    }
  }

  static bool _isThere(Duration? written, Duration at) =>
      written != null && (at - written).abs() < const Duration(seconds: 2);

  void save(
    AnimeStreamController controller,
    Duration at,
    Duration? total, {
    required bool soundOnly,
    bool history = false,
  }) {
    if (!_played) return;
    if (!_isThere(_saved, at)) {
      _saved = at;
      controller.setCurrentPosition(
        at,
        total,
        save: true,
        soundOnly: soundOnly,
      );
    }
    if (history && !_isThere(_told, at)) {
      _told = at;
      controller.setHistoryUpdate(elapsedSeconds: watched.elapsed.inSeconds);
      watched.reset();
    }
  }

  void ended(Duration at) {
    _saved = _told = at;
    watched.reset();
  }

  void restart() {
    lookingFrom = null;
    _played = false;
    _saved = _told = null;
    watched
      ..reset()
      ..start();
  }
}
