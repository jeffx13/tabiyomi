import 'dart:typed_data';
import 'dart:ui';

import 'package:mangayomi/eval/aidoku/log.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/host_canvas.dart';

Future<Uint8List> drawForAidoku(AidokuDrawing drawing) async {
  try {
    final families = <Uint8List, String>{};
    for (final AidokuMark(:shape) in drawing.marks) {
      if (shape case AidokuShape_Text(font: AidokuFont(:final file?))) {
        if (families.containsKey(file)) continue;
        final family = 'aidoku-${Object.hashAll(file)}';
        await loadFontFromList(file, fontFamily: family);
        families[file] = family;
      }
    }
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    for (final mark in drawing.marks) {
      canvas.save();
      final [a, b, c, d, e, f] = mark.transform;
      canvas.transform(
        Float64List.fromList([a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, e, f, 0, 1]),
      );
      _draw(canvas, mark.shape, Color(mark.color), families);
      canvas.restore();
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(drawing.width, drawing.height);
    final pixels = await image.toByteData(format: .rawStraightRgba);
    image.dispose();
    picture.dispose();
    return pixels!.buffer.asUint8List();
  } catch (e, st) {
    AidokuLog.error('Canvas', 'cannot draw', e, st);
    return Uint8List(0);
  }
}

void _draw(
  Canvas canvas,
  AidokuShape shape,
  Color color,
  Map<Uint8List, String> families,
) {
  switch (shape) {
    case AidokuShape_Fill(:final path):
      canvas.drawPath(_pathOf(path), Paint()..color = color);
    case AidokuShape_Stroke():
      final paint = Paint()
        ..color = color
        ..style = .stroke
        ..strokeWidth = shape.width
        ..strokeCap = const [
          StrokeCap.round,
          StrokeCap.square,
          StrokeCap.butt,
        ][shape.cap]
        ..strokeJoin = const [
          StrokeJoin.round,
          StrokeJoin.bevel,
          StrokeJoin.miter,
        ][shape.join]
        ..strokeMiterLimit = shape.miterLimit;
      canvas.drawPath(
        _dashed(_pathOf(shape.path), shape.dashes, shape.dashOffset),
        paint,
      );
    case AidokuShape_Text(
      :final text,
      :final size,
      :final x,
      :final y,
      :final font,
    ):
      final style = TextStyle(
        color: color,
        fontSize: size,
        fontWeight: FontWeight(font.weight),
        fontFamily: families[font.file] ?? font.family,
      );
      final paragraph =
          (ParagraphBuilder(ParagraphStyle(height: 1))
                ..pushStyle(style)
                ..addText(text))
              .build()
            ..layout(const ParagraphConstraints(width: double.infinity));
      canvas.drawParagraph(paragraph, Offset(x, y));
      paragraph.dispose();
  }
}

Path _pathOf(List<AidokuPathStep> steps) {
  final path = Path();
  for (final step in steps) {
    switch (step) {
      case AidokuPathStep_MoveTo(:final field0, :final field1):
        path.moveTo(field0, field1);
      case AidokuPathStep_LineTo(:final field0, :final field1):
        path.lineTo(field0, field1);
      case AidokuPathStep_QuadTo(
        :final field0,
        :final field1,
        :final field2,
        :final field3,
      ):
        path.quadraticBezierTo(field0, field1, field2, field3);
      case AidokuPathStep_CubicTo(
        :final field0,
        :final field1,
        :final field2,
        :final field3,
        :final field4,
        :final field5,
      ):
        path.cubicTo(field0, field1, field2, field3, field4, field5);
      case AidokuPathStep_Arc(
        field0: final x,
        field1: final y,
        field2: final radius,
        field3: final start,
        field4: final sweep,
      ):
        path.arcTo(
          Rect.fromCircle(center: Offset(x, y), radius: radius),
          start,
          sweep,
          false,
        );
      case AidokuPathStep_Close():
        path.close();
    }
  }
  return path;
}

Path _dashed(Path path, List<double> dashes, double offset) {
  final round = dashes.fold(0.0, (sum, dash) => sum + dash);
  if (round <= 0) return path;
  final pieces = Path();
  for (final metric in path.computeMetrics()) {
    var at = -(offset % round);
    for (var i = 0; at < metric.length; i++) {
      final end = at + dashes[i % dashes.length];
      if (i.isEven && end > 0) {
        pieces.addPath(metric.extractPath(at < 0 ? 0 : at, end), Offset.zero);
      }
      at = end;
    }
  }
  return pieces;
}
