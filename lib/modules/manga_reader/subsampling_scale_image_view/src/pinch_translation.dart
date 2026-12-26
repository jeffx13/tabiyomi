import 'dart:ui';

Offset pinchTranslation({
  required Offset translateStart,
  required Offset focalStart,
  required Offset focal,
  required double scaleRatio,
}) => focal - (focalStart - translateStart) * scaleRatio;
