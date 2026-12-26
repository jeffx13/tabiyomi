import 'dart:async';

import 'package:flutter/foundation.dart';

enum SleepEnd { chapter, file }

@immutable
class Sleep {
  const Sleep.after(Duration this.length, {Duration? left})
    : end = null,
      left = left ?? length;

  const Sleep.at(SleepEnd this.end, {this.length, this.left});

  final SleepEnd? end;
  final Duration? length;
  final Duration? left;

  double get share => switch ((length, left)) {
    (final length?, final left?) when length > Duration.zero =>
      (left.inMilliseconds / length.inMilliseconds).clamp(0, 1),
    _ => 1,
  };

  int? get minutes => switch (left) {
    final left? =>
      (left.inMilliseconds / Duration.millisecondsPerMinute).ceil(),
    null => null,
  };
}

class SleepTimer extends ValueNotifier<Sleep?> {
  SleepTimer() : super(null);

  DateTime Function() clock = DateTime.now;

  ({Object owner, bool Function() plays, VoidCallback asleep})? _player;

  Timer? _ticks;
  int _ticked = 0;

  ({DateTime at, Sleep sleep})? _slept;

  DateTime? _stopsAt;

  late final ValueNotifier<int?> minutes = ValueNotifier(value?.minutes);

  void attach(
    Object owner, {
    required bool Function() plays,
    required VoidCallback asleep,
  }) {
    _player = (owner: owner, plays: plays, asleep: asleep);
    _keepCounting();
  }

  void detach(Object owner) {
    if (_player?.owner != owner) return;
    _player = null;
    _keepCounting();
  }

  void set(Sleep? sleep) {
    _slept = null;
    value = sleep;
  }

  @override
  set value(Sleep? sleep) {
    super.value = sleep;
    minutes.value = sleep == null ? null : sleep.minutes ?? 0;
    _keepCounting();
  }

  bool get atAnEnd => value?.end != null;

  void follow({Duration? length, Duration? left}) {
    final end = value?.end;
    if (end == null || left?.inSeconds == value?.left?.inSeconds) return;
    value = Sleep.at(end, length: length, left: left);
  }

  DateTime? get stopsAt {
    final left = value?.left;
    if (left == null) return _stopsAt = null;
    final at = clock().add(left);
    final said = _stopsAt;
    if (said != null &&
        at.difference(said).abs() < const Duration(seconds: 2)) {
      return said;
    }
    return _stopsAt = at;
  }

  void fallAsleep() {
    final sleep = value;
    if (sleep == null) return;
    value = null;
    _slept = (at: clock(), sleep: sleep);
    _player?.asleep();
  }

  Sleep? again() {
    final slept = _slept;
    _slept = null;
    if (slept == null ||
        clock().difference(slept.at) > const Duration(minutes: 5)) {
      return null;
    }
    final Sleep(:end, :length) = slept.sleep;
    return end == null ? Sleep.after(length!) : Sleep.at(end);
  }

  void _keepCounting() {
    final counts = _player != null && value != null && !atAnEnd;
    if (counts == (_ticks != null)) return;
    _ticks?.cancel();
    _ticked = 0;
    _ticks = !counts
        ? null
        : Timer.periodic(const Duration(seconds: 1), (ticks) {
            final passed = ticks.tick - _ticked;
            _ticked = ticks.tick;
            if (_player!.plays()) _count(Duration(seconds: passed));
          });
  }

  void _count(Duration played) {
    final Sleep(:length, :left) = value!;
    final rest = left! - played;
    if (rest <= Duration.zero) return fallAsleep();
    value = Sleep.after(length!, left: rest);
  }

  @override
  void dispose() {
    _ticks?.cancel();
    minutes.dispose();
    super.dispose();
  }
}
