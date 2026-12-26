import 'dart:math' as math;

import 'package:flutter/painting.dart';

class PictureView {
  const PictureView({
    required this.drawn,
    required this.region,
    this.rotation = 0,
  });

  factory PictureView.fitted(
    BoxFit fit, {
    required Size box,
    required Rect region,
    int rotation = 0,
  }) {
    final shown = rotation % 180 == 0 ? region.size : region.size.flipped;
    final sizes = applyBoxFit(fit, shown, box);
    final scale = sizes.destination.width / sizes.source.width;
    return PictureView(
      drawn: Alignment.center.inscribe(shown * scale, Offset.zero & box),
      region: region,
      rotation: rotation,
    );
  }

  final Rect drawn;
  final Rect region;
  final int rotation;

  Offset toPicture(Offset point) {
    final u = (point.dx - drawn.left) / drawn.width;
    final v = (point.dy - drawn.top) / drawn.height;
    final (x, y) = switch (rotation) {
      90 => (v, 1 - u),
      180 => (1 - u, 1 - v),
      270 => (1 - v, u),
      _ => (u, v),
    };
    return region.topLeft + Offset(x * region.width, y * region.height);
  }

  Offset _ofPoint(Offset point) {
    final x = (point.dx - region.left) / region.width;
    final y = (point.dy - region.top) / region.height;
    final (u, v) = switch (rotation) {
      90 => (1 - y, x),
      180 => (1 - x, 1 - y),
      270 => (y, 1 - x),
      _ => (x, y),
    };
    return drawn.topLeft + Offset(u * drawn.width, v * drawn.height);
  }

  Rect toView(Rect area) =>
      Rect.fromPoints(_ofPoint(area.topLeft), _ofPoint(area.bottomRight));

  double get scale =>
      drawn.width / (rotation % 180 == 0 ? region.width : region.height);

  void onto(Canvas canvas) {
    final corner = _ofPoint(region.topLeft);
    canvas
      ..translate(corner.dx, corner.dy)
      ..rotate(rotation * math.pi / 180)
      ..scale(scale)
      ..translate(-region.left, -region.top)
      ..clipRect(region);
  }
}
