import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

class ShioriChips extends StatelessWidget {
  const ShioriChips({
    super.key,
    this.alignment = WrapAlignment.start,
    required this.children,
  }) : _line = false;

  const ShioriChips.line({super.key, required this.children})
    : alignment = WrapAlignment.start,
      _line = true;

  final bool _line;
  final WrapAlignment alignment;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _line
      ? SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
          child: Row(spacing: ShioriSpace.s8, children: children),
        )
      : Wrap(
          alignment: alignment,
          spacing: ShioriSpace.s8,
          runSpacing:
              Theme.of(context).materialTapTargetSize ==
                  MaterialTapTargetSize.padded
              ? 0
              : ShioriSpace.s8,
          children: children,
        );
}
