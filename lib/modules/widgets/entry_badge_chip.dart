import 'package:mangayomi/modules/widgets/text_lines_height.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class EntryBadgeChip extends StatelessWidget {
  const EntryBadgeChip({
    super.key,
    required this.label,
    this.tone,
    this.semanticLabel,
    this.icon,
  });

  final IconData? icon;

  final String label;
  final ShioriStatus? tone;

  final String? semanticLabel;

  static ShioriStatus accent(BuildContext context) {
    final ink = context.shiori.color.accentInk;
    return ShioriStatus(ink, ShioriColors.onFill(ink));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final tone = this.tone ?? ShioriStatus(tokens.color.ink3, tokens.color.fg);
    final style = tokens.text.badge.copyWith(color: tone.foreground);
    return Container(
      constraints: BoxConstraints(minWidth: tokens.scaled(18)),
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s4 + 1,
        vertical: 1,
      ),
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(ShioriShape.badge),
      ),
      child: icon != null
          ? SizedBox(
              height: textLinesHeight(context, style, 1),
              child: Icon(
                icon,
                size: tokens.scaled(14),
                color: tone.foreground,
                semanticLabel: semanticLabel ?? label,
              ),
            )
          : Text(
              label,
              semanticsLabel: semanticLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: style,
            ),
    );
  }
}
