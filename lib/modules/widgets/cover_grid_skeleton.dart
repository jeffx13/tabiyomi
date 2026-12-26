import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/gridview_widget.dart';
import 'package:shiori/shiori.dart';

class CoverGridSkeleton extends StatelessWidget {
  const CoverGridSkeleton({
    super.key,
    this.gridSize,
    this.childAspectRatio = 0.69,
  });

  final int? gridSize;

  final double childAspectRatio;

  @override
  Widget build(BuildContext context) {
    return GridViewWidget(
      itemCount: 12,
      gridSize: gridSize,
      childAspectRatio: childAspectRatio,
      itemBuilder: (context, index) => const _CoverPlaceholder(),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: ShioriSkeleton.box(radius: ShioriShape.cover)),
          SizedBox(height: ShioriSpace.s8),
          FractionallySizedBox(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 0.72,
            child: ShioriSkeleton.line(),
          ),
        ],
      ),
    );
  }
}

class CoverCardSkeleton extends StatelessWidget {
  const CoverCardSkeleton({
    super.key,
    required this.width,
    required this.coverHeight,
  });

  final double width;
  final double coverHeight;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ShioriSpace.s8,
      children: [
        ShioriSkeleton.box(height: coverHeight, radius: ShioriShape.cover),
        const ShioriSkeleton.line(),
      ],
    ),
  );
}
