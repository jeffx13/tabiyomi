import 'dart:math';
import 'dart:ui';

const double tallImageMinAspect = 3;

const double tallImageSliceAspect = 2;

/// Decoding a long strip whole can get the app killed for memory
List<Rect> tallImageSlices(double width, double height) {
  if (width <= 0 || height <= width * tallImageMinAspect) return const [];
  final count = (height / (width * tallImageSliceAspect)).ceil();
  final sliceHeight = (height / count).floorToDouble();
  return [
    for (var i = 0; i < count; i++)
      Rect.fromLTRB(
        0,
        i * sliceHeight,
        width,
        i == count - 1 ? height : min(height, (i + 1) * sliceHeight),
      ),
  ];
}
