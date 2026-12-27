import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/cover_grid_layout.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

class GridViewWidget extends StatelessWidget {
  const GridViewWidget({
    super.key,
    this.controller,
    this.physics,
    required this.itemCount,
    required this.itemBuilder,
    this.named = false,
    this.gridSize,
    this.footer,
  });

  final ScrollController? controller;

  final ScrollPhysics? physics;
  final int? itemCount;

  final bool named;
  final Widget? Function(BuildContext, int) itemBuilder;
  final int? gridSize;

  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final layout = coverGridLayout(context, columns: gridSize, named: named);
    return Container(
      color: context.shiori.color.ink0,
      child: CustomScrollView(
        controller: controller,
        physics: physics,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: layout.room,
            sliver: SliverGrid.builder(
              gridDelegate: layout.delegate,
              itemCount: itemCount,
              itemBuilder: itemBuilder,
            ),
          ),
          if (footer case final footer?) SliverToBoxAdapter(child: footer),
          SliverPadding(padding: pageBottomInsets(context)),
        ],
      ),
    );
  }
}
