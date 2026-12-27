import 'package:material_ui/material_ui.dart';

/// Font size alone underestimates height, and CJK fonts are taller
double textLinesHeight(
  BuildContext context,
  TextStyle style,
  int count, {
  String line = 'Hg\u6F22',
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: List.filled(count, line).join('\n'),
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}
