import 'package:intl/intl.dart' show Bidi;
import 'package:material_ui/material_ui.dart';

TextDirection directionOf(String text) =>
    Bidi.detectRtlDirectionality(text) ? TextDirection.rtl : TextDirection.ltr;

class InOwnDirection extends StatelessWidget {
  const InOwnDirection(this.text, {super.key, required this.child});

  final String text;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final own = directionOf(text);
    if (own == Directionality.of(context)) return child;
    return Directionality(
      textDirection: own,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        heightFactor: 1,
        child: child,
      ),
    );
  }
}
