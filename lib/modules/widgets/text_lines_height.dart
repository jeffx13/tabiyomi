import 'package:material_ui/material_ui.dart';

double textLinesHeight(BuildContext context, TextStyle style, int count) {
  final painter = TextPainter(
    text: TextSpan(
      text: List.filled(count, 'Hg\u6F22').join('\n'),
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}
