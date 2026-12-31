import 'dart:math' as math;

import 'package:mangayomi/modules/widgets/text_lines_height.dart';
import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class BottomTextWidget extends StatelessWidget {
  final bool isLoading;
  final String text;
  final bool isComfortableGrid;
  final int? maxLines;
  final Color? textColor;
  final bool? isTorrent;

  final double endInset;

  final double under;

  final bool tight;

  static TextStyle nameStyle(BuildContext context) {
    final tokens = context.shiori;
    return tokens.text.card.copyWith(
      fontSize: math.max(12, tokens.scaled(12)),
      color: tokens.color.fg,
    );
  }

  const BottomTextWidget({
    super.key,
    required this.text,
    this.isLoading = false,
    this.isComfortableGrid = false,
    this.maxLines = 2,
    this.textColor,
    this.isTorrent = false,
    this.endInset = 0,
    this.under = 0,
    this.tight = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final lines = isTorrent! ? 8 : maxLines;
    if (isComfortableGrid) {
      final style = nameStyle(context).copyWith(color: textColor);
      return Padding(
        padding: EdgeInsetsDirectional.only(
          start: tight ? 0 : ShioriSpace.s4,
          bottom: ShioriSpace.s4,
        ),
        child: SizedBox(
          height: tight ? textLinesHeight(context, style, lines!) : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Expanded(child: _name(style, lines))],
          ),
        ),
      );
    }
    final label = Padding(
      padding: EdgeInsetsDirectional.only(
        start: ShioriSpace.s4,
        end: ShioriSpace.s4 + endInset,
        bottom: ShioriSpace.s4 + under,
      ),
      child: _name(
        (tight ? nameStyle(context) : tokens.text.card).copyWith(
          color: textColor ?? Colors.white,
          shadows: const [Shadow(color: ShioriScrim.shadow, blurRadius: 3)],
        ),
        lines,
      ),
    );
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: isLoading
          ? label
          : Container(
              constraints: BoxConstraints(minHeight: isTorrent! ? 200 : 70),
              alignment: AlignmentDirectional.bottomStart,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, ShioriScrim.underText],
                ),
              ),
              child: label,
            ),
    );
  }

  Widget _name(TextStyle style, int? lines) =>
      WholeText.name(text, style: style, maxLines: lines);
}
