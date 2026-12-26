// shiori-file: timings set by the finger's speed and the page's size, not
// by the motion scale, as the reader's gestures are physical.
import 'dart:math';

import 'package:flutter/animation.dart';

abstract final class ReaderMotion {
  static const Curve quinticOut = _QuinticOut();

  static const Duration maxSettle = Duration(milliseconds: 600);

  static Duration settle({
    required double distance,
    required double extent,
    double velocity = 0,
  }) {
    distance = distance.abs();
    velocity = velocity.abs();
    if (extent <= 0 || distance == 0) return Duration.zero;
    final int ms;
    if (velocity > 0) {
      final half = extent / 2;
      final ratio = min(1.0, distance / extent);
      final eased = half + half * sin((ratio - 0.5) * 0.3 * pi / 2);
      ms = 4 * (1000 * eased / velocity).round();
    } else {
      ms = ((distance / extent + 1) * 100).round();
    }
    return Duration(milliseconds: min(ms, maxSettle.inMilliseconds));
  }

  static Duration scroll({required double distance, required double extent}) {
    if (extent <= 0) return Duration.zero;
    final ms = ((distance.abs() / extent + 1) * 300).round();
    return Duration(milliseconds: min(ms, 2000));
  }

  static Duration doubleTapZoom(int? speed) => switch (speed) {
    0 => const Duration(milliseconds: 1),
    2 => const Duration(milliseconds: 250),
    _ => const Duration(milliseconds: 500),
  };

  static Duration stripDoubleTapZoom(int? speed) => speed == 0
      ? const Duration(milliseconds: 1)
      : const Duration(milliseconds: 200);

  static const double flingTravel = 0.2;
  static const Duration flingDuration = Duration(milliseconds: 400);
}

class _QuinticOut extends Curve {
  const _QuinticOut();

  @override
  double transformInternal(double t) {
    final u = t - 1;
    return u * u * u * u * u + 1;
  }
}
