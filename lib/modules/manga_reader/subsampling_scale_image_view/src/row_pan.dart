import 'dart:math';
import 'dart:ui';

Offset rowPanTarget({
  required Offset translation,
  required Size shown,
  required Size view,
  required bool down,
  required bool rightToLeft,
}) {
  final dy = down
      ? max(translation.dy - view.height, view.height - shown.height)
      : min(translation.dy + view.height, 0.0);
  var dx = translation.dx;
  if (shown.width > view.width) {
    final toRight = down == rightToLeft;
    dx = toRight ? view.width - shown.width : 0.0;
  }
  return Offset(dx, dy);
}
