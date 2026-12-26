import 'package:media_kit/media_kit.dart';

/// mpv counts a negative seek target from the end
Duration clampedSeekTarget(Duration from, Duration delta, Duration duration) {
  final target = from + delta;
  if (target < Duration.zero) return Duration.zero;
  if (duration > Duration.zero && target > duration) return duration;
  return target;
}

/// mpv reports the old position until a seek lands
final _underway = Expando<Duration>();

extension SeekClamped on Player {
  Future<void> seekClamped(Duration delta) {
    final place = state.position;
    final going = _underway[this];
    final target = clampedSeekTarget(going ?? place, delta, state.duration);
    if (going == null) {
      stream.position
          .firstWhere(
            (at) => (at - place).abs() > const Duration(seconds: 1),
            orElse: () => place,
          )
          .whenComplete(() => _underway[this] = null);
    }
    _underway[this] = target;
    return seek(target);
  }
}
