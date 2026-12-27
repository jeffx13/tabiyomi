import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/widgets/gridview_widget.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

class TitlesSkeleton extends StatelessWidget {
  const TitlesSkeleton({super.key, required this.display, this.gridSize});

  final DisplayType display;
  final int? gridSize;

  @override
  Widget build(BuildContext context) {
    const still = NeverScrollableScrollPhysics();
    final named = display == DisplayType.comfortableGrid;
    const cover = ShioriSkeleton.box(radius: ShioriShape.cover);
    return ShioriLoadingRegion(
      label: context.l10n.loading,
      child: display == DisplayType.list
          ? ListView(
              physics: still,
              children: [for (var i = 0; i < 8; i++) const ShioriSkeletonRow()],
            )
          : GridViewWidget(
              physics: still,
              itemCount: 12,
              gridSize: gridSize,
              named: named,
              itemBuilder: (_, _) => Padding(
                padding: isTv
                    ? const EdgeInsets.all(ShioriSpace.s8)
                    : EdgeInsets.zero,
                child: named
                    ? const Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: ShioriSpace.s8,
                        children: [
                          Expanded(child: cover),
                          FractionallySizedBox(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: 0.72,
                            child: ShioriSkeleton.line(),
                          ),
                        ],
                      )
                    : cover,
              ),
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
