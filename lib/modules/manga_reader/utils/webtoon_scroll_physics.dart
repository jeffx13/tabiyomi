import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/modules/manga_reader/utils/reader_motion.dart';

class WebtoonScrollPhysics extends ClampingScrollPhysics {
  const WebtoonScrollPhysics({super.parent});

  /// UIScrollView.decelerationRate.normal (0.998 per ms) over a second
  static const double iosDrag = 0.135;

  @override
  WebtoonScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      WebtoonScrollPhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final simulation = super.createBallisticSimulation(position, velocity);
    if (simulation is! ClampingScrollSimulation || !_glidesLikeIos) {
      return simulation;
    }
    return _StopAtEdges(
      FrictionSimulation(
        iosDrag,
        position.pixels,
        velocity,
        tolerance: toleranceFor(position),
      ),
      position.minScrollExtent,
      position.maxScrollExtent,
    );
  }

  bool get _glidesLikeIos => switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.macOS => true,
    _ => false,
  };
}

class _StopAtEdges extends Simulation {
  _StopAtEdges(this._glide, this._min, this._max)
    : super(tolerance: _glide.tolerance);

  final Simulation _glide;
  final double _min;
  final double _max;

  @override
  double x(double time) => _glide.x(time).clamp(_min, _max);

  bool _atEdge(double time) {
    final x = _glide.x(time);
    final v = _glide.dx(time);
    return (x <= _min && v <= 0) || (x >= _max && v >= 0);
  }

  @override
  double dx(double time) => _atEdge(time) ? 0 : _glide.dx(time);

  @override
  bool isDone(double time) => _atEdge(time) || _glide.isDone(time);
}

double stripFlingVelocity({
  required double offset,
  required double maxOffset,
  required double velocity,
}) {
  final target = offset + velocity * ReaderMotion.flingTravel;
  if (target.abs() <= maxOffset) return 0;
  return -velocity;
}

void glideStrip(ScrollController controller, double velocity) {
  if (!controller.hasClients) return;
  final position = controller.position;
  if (position is ScrollPositionWithSingleContext) {
    position.goBallistic(velocity);
  }
}
