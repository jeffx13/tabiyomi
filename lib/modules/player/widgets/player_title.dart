import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class PlayerTitle extends StatelessWidget {
  const PlayerTitle({super.key, required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  static const double _arrow = 20;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ShioriShape.card),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: context.shiori.density.minTarget,
        ),
        child: switch (child) {
          Text(:final data?, :final style, :final maxLines) => LayoutBuilder(
            builder: (context, room) =>
                _words(context, data, style, maxLines, room.maxWidth),
          ),
          _ => _beside(context, child),
        },
      ),
    ),
  );

  Widget _icon(double size) => Icon(
    Symbols.chevron_right_rounded,
    size: size,
    color: Colors.white.withValues(alpha: Alphas.secondary),
  );

  Widget _beside(BuildContext context, Widget name) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: ShioriSpace.s4,
    children: [
      Flexible(child: name),
      _icon(context.shiori.scaled(_arrow)),
    ],
  );

  static bool _arrowAlone(TextPainter painter, String words) {
    final arrow = painter.inlinePlaceholderBoxes?.singleOrNull;
    final last = painter
        .getBoxesForSelection(
          TextSelection(
            baseOffset: words.length - 1,
            extentOffset: words.length,
          ),
        )
        .lastOrNull;
    return arrow != null && last != null && arrow.top >= last.bottom;
  }

  Widget _words(
    BuildContext context,
    String words,
    TextStyle? style,
    int? maxLines,
    double width,
  ) {
    final all = DefaultTextStyle.of(context).style.merge(style);
    TextSpan span(Widget arrow) => TextSpan(
      style: all,
      children: [
        // U+2060 makes the arrow wrap together with the last word
        TextSpan(text: '$words\u2060'),
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: arrow),
      ],
    );
    final scale = MediaQuery.textScalerOf(context).scale(_arrow) / _arrow;
    final painter =
        TextPainter(
            text: span(const SizedBox.shrink()),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: maxLines,
          )
          ..setPlaceholderDimensions([
            PlaceholderDimensions(
              size: Size.square(_arrow * scale),
              alignment: PlaceholderAlignment.middle,
            ),
          ])
          ..layout(maxWidth: width);
    final apart = painter.didExceedMaxLines || _arrowAlone(painter, words);
    painter.dispose();
    if (apart) return _beside(context, child);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text.rich(span(_icon(_arrow)), maxLines: maxLines)),
      ],
    );
  }
}
