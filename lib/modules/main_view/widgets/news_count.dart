import 'package:material_ui/material_ui.dart';

class NewsCount extends StatelessWidget {
  const NewsCount(this.count, {super.key});

  final int count;

  static const _most = 1.3;

  static String _label(int count) => count > 999 ? '999+' : '$count';

  static double widthOf(BuildContext context, int count) {
    final badge = Theme.of(context).badgeTheme;
    final words = TextPainter.computeWidth(
      text: TextSpan(
        text: _label(count),
        style: badge.textStyle ?? Theme.of(context).textTheme.labelSmall,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: _most),
    );
    return (words + 8).clamp(16, double.infinity).ceilToDouble();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: _most,
    child: Badge(label: Text(_label(count))),
  );
}
