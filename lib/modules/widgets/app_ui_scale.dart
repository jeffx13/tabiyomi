import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class AppUiScale extends StatelessWidget {
  const AppUiScale({super.key, required this.child, this.scale = 1.0});

  final Widget child;
  final double scale;

  static const double referenceWidth = 1280.0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final s = scale <= 0 ? 1.0 : scale;
    // TV is always scaled to the reference width, even at scale 1
    if (!isTv && s == 1.0) return child;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) return child;

        final double designWidth = isTv ? referenceWidth / s : w / s;
        final ratio = designWidth / w;
        final designSize = Size(designWidth, h * ratio);

        // Under loose constraints FittedBox shrinks and leaves blank edges
        return SizedBox(
          width: w,
          height: h,
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox.fromSize(
              size: designSize,
              child: MediaQuery(
                data: mq.copyWith(
                  size: designSize,
                  padding: mq.padding * ratio,
                  viewPadding: mq.viewPadding * ratio,
                  viewInsets: mq.viewInsets * ratio,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
