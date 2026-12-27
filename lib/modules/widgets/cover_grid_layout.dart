import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/bottom_text_widget.dart';
import 'package:mangayomi/modules/widgets/text_lines_height.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

const coverGridGap = ShioriSpace.s8;

const _narrowest = 110.0;

int coverColumns(double width) =>
    math.max(3, (width + coverGridGap) ~/ (_narrowest + coverGridGap));

({EdgeInsets room, SliverGridDelegate delegate}) coverGridLayout(
  BuildContext context, {
  required int? columns,
  required bool named,
}) {
  if (isTv) {
    final aspect = named ? 0.642 : 0.69;
    return (
      room: const EdgeInsets.all(ShioriSpace.s12),
      delegate: columns == null || columns == 0
          ? SliverGridDelegateWithMaxCrossAxisExtent(
              childAspectRatio: aspect,
              maxCrossAxisExtent: 150,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            )
          : SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              childAspectRatio: aspect,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
    );
  }
  return (
    room: const EdgeInsets.fromLTRB(
      ShioriSpace.s16,
      ShioriSpace.s12,
      ShioriSpace.s16,
      0,
    ),
    delegate: CoverGridDelegate(
      columns: columns,
      below: named
          ? textLinesHeight(context, BottomTextWidget.nameStyle(context), 2) +
                ShioriSpace.s8
          : 0,
    ),
  );
}

class CoverGridDelegate extends SliverGridDelegate {
  const CoverGridDelegate({this.columns, this.below = 0});

  final int? columns;
  final double below;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent;
    final count = columns == null || columns == 0
        ? coverColumns(width)
        : columns!;
    final cover = math.max(0.0, (width - coverGridGap * (count - 1)) / count);
    final height = cover / coverAspect + below;
    return SliverGridRegularTileLayout(
      crossAxisCount: count,
      mainAxisStride: height + coverGridGap,
      crossAxisStride: cover + coverGridGap,
      childMainAxisExtent: height,
      childCrossAxisExtent: cover,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(CoverGridDelegate oldDelegate) =>
      oldDelegate.columns != columns || oldDelegate.below != below;
}
