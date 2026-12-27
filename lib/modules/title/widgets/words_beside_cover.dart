import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:mangayomi/modules/widgets/next_release_line.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

enum WordsPart { names, state, trouble, release }

class WordsBesideCover
    extends SlottedMultiChildRenderObjectWidget<WordsPart, RenderBox> {
  const WordsBesideCover({
    super.key,
    required this.names,
    required this.state,
    required this.trouble,
    required this.release,
  });

  final Widget names;
  final Widget state;
  final Widget? trouble;
  final Widget release;

  @override
  Iterable<WordsPart> get slots => WordsPart.values;

  @override
  Widget? childForSlot(WordsPart slot) {
    final child = switch (slot) {
      WordsPart.names => names,
      WordsPart.state => state,
      WordsPart.trouble => trouble,
      WordsPart.release => release,
    };
    return child == null
        ? null
        : Align(
            alignment: AlignmentDirectional.topStart,
            heightFactor: 1,
            child: child,
          );
  }

  @override
  SlottedContainerRenderObjectMixin<WordsPart, RenderBox> createRenderObject(
    BuildContext context,
  ) => _RenderWords();
}

class _RenderWords extends RenderBox
    with SlottedContainerRenderObjectMixin<WordsPart, RenderBox> {
  var _instead = false;

  Iterable<RenderBox> get _shown => [
    for (final part in WordsPart.values)
      if (!_instead || part != WordsPart.state) ?childForSlot(part),
  ];

  static BoxParentData _placeOf(RenderBox child) =>
      child.parentData! as BoxParentData;

  @override
  void performLayout() {
    final wide = BoxConstraints.tightFor(width: constraints.maxWidth);
    final [names, state, trouble, release] = [
      for (final part in WordsPart.values)
        (childForSlot(
              part,
            )?..layout(wide, parentUsesSize: true))?.size.height ??
            0.0,
    ];
    final all = names + state + release;
    size = constraints.constrain(Size(constraints.maxWidth, all));
    final top = (size.height - all) / 2;
    final foot =
        math.max(constraints.minHeight + ShioriSpace.s8, all) + ShioriSpace.s8;
    final words = release > NextReleaseLine.room
        ? release
        : math.min(release, trouble);
    final under = top + names + state;
    _instead = trouble > 0 && under + trouble + words > foot - 2;
    for (final (part, y) in [
      (WordsPart.names, top),
      (WordsPart.state, top + names),
      (WordsPart.trouble, _instead ? top + names : under),
      (WordsPart.release, _instead ? under : under + trouble),
    ]) {
      if (childForSlot(part) case final child?) {
        _placeOf(child).offset = Offset(0, y);
      }
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in _shown) {
      context.paintChild(child, _placeOf(child).offset + offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _shown.any(
        (child) => result.addWithPaintOffset(
          offset: _placeOf(child).offset,
          position: position,
          hitTest: (result, at) => child.hitTest(result, position: at),
        ),
      );

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      _shown.forEach(visitor);
}
