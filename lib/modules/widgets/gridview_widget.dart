import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class GridViewWidget extends StatelessWidget {
  final ScrollController? controller;

  final ScrollPhysics? physics;
  final int? itemCount;
  final double? childAspectRatio;
  final Widget? Function(BuildContext, int) itemBuilder;
  final int? gridSize;
  const GridViewWidget({
    super.key,
    this.controller,
    this.physics,
    required this.itemCount,
    required this.itemBuilder,
    this.childAspectRatio = 0.69,
    this.gridSize,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.shiori.color.ink0,
      child: GridView.builder(
        padding:
            (isTv
                    ? const EdgeInsets.fromLTRB(
                        ShioriSpace.s12,
                        ShioriSpace.s12,
                        ShioriSpace.s12,
                        ShioriSpace.s12,
                      )
                    : const EdgeInsets.fromLTRB(9, ShioriSpace.s12, 9, 0))
                .add(pageBottomInsets(context)),
        controller: controller,
        physics: physics,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        gridDelegate: (gridSize == null || gridSize == 0)
            ? SliverGridDelegateWithMaxCrossAxisExtent(
                childAspectRatio: childAspectRatio!,
                maxCrossAxisExtent: isTv ? 150 : 220,
                crossAxisSpacing: isTv ? 10 : 0,
                mainAxisSpacing: isTv ? 10 : 0,
              )
            : SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: gridSize!,
                childAspectRatio: childAspectRatio!,
                crossAxisSpacing: isTv ? 10 : 0,
                mainAxisSpacing: isTv ? 10 : 0,
              ),
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      ),
    );
  }
}
