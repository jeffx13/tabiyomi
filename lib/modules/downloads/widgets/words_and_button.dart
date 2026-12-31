import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class WordsAndButton extends StatelessWidget {
  const WordsAndButton({super.key, required this.words, required this.button});

  final Widget words;
  final ShioriButton button;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return LayoutBuilder(
      builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        final label = TextPainter(
          text: TextSpan(
            text: button.label,
            style: tokens.text.row.copyWith(fontWeight: FontWeight.w700),
          ),
          textDirection: Directionality.of(context),
          textScaler: scaler,
        )..layout();
        final taken =
            label.width +
            2 * ShioriSpace.s16 +
            tokens.scaled(20) +
            ShioriSpace.s8 +
            ShioriSpace.s12;
        label.dispose();
        return box.maxWidth - taken >= scaler.scale(110)
            ? Row(
                spacing: ShioriSpace.s12,
                children: [
                  Expanded(child: words),
                  button,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: ShioriSpace.s8,
                children: [words, button],
              );
      },
    );
  }
}
