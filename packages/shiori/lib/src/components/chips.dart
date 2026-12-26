import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

class ShioriChips extends StatelessWidget {
  const ShioriChips({
    super.key,
    this.alignment = WrapAlignment.start,
    required this.children,
  });

  final WrapAlignment alignment;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: alignment,
    spacing: ShioriSpace.s8,
    runSpacing:
        Theme.of(context).materialTapTargetSize == MaterialTapTargetSize.padded
        ? 0
        : ShioriSpace.s8,
    children: children,
  );
}
