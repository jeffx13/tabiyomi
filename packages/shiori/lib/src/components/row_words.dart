import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../tokens.dart';

enum RowPart { title, value, note, arrow }

class RowWords extends SlottedMultiChildRenderObjectWidget<RowPart, RenderBox> {
  const RowWords({
    super.key,
    required this.title,
    this.value,
    this.note,
    this.arrow,
  });

  final Widget title;
  final Widget? value;
  final Widget? note;
  final Widget? arrow;

  @override
  Iterable<RowPart> get slots => RowPart.values;

  @override
  Widget? childForSlot(RowPart slot) => switch (slot) {
    RowPart.title => title,
    RowPart.value => value,
    RowPart.note => note,
    RowPart.arrow => arrow,
  };

  @override
  SlottedContainerRenderObjectMixin<RowPart, RenderBox> createRenderObject(
    BuildContext context,
  ) => _RenderRowWords(Directionality.of(context), _isLarge(context));

  @override
  void updateRenderObject(
    BuildContext context,
    SlottedContainerRenderObjectMixin<RowPart, RenderBox> renderObject,
  ) => (renderObject as _RenderRowWords)
    ..textDirection = Directionality.of(context)
    ..large = _isLarge(context);

  bool _isLarge(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) > 15;
}

class _RenderRowWords extends RenderBox
    with SlottedContainerRenderObjectMixin<RowPart, RenderBox> {
  _RenderRowWords(this._textDirection, this._large);

  static const _between = ShioriSpace.s16, _under = 2.0;
  static const _beforeArrow = ShioriSpace.s4;

  static const _narrow = 0.4;

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  bool _large;
  set large(bool value) {
    if (value == _large) return;
    _large = value;
    markNeedsLayout();
  }

  @override
  Iterable<RenderBox> get children => RowPart.values.map(childForSlot).nonNulls;

  bool _beside(double width) {
    final value = childForSlot(RowPart.value);
    if (value == null) return false;
    final wide = value.getMaxIntrinsicWidth(double.infinity);
    final title = childForSlot(RowPart.title)!;
    return !_large && wide <= width * _narrow ||
        title.getMaxIntrinsicWidth(double.infinity) + _between + wide <= width;
  }

  double _place(double whole, Size Function(RenderBox, BoxConstraints) size) {
    final title = childForSlot(RowPart.title)!;
    final value = childForSlot(RowPart.value);
    final note = childForSlot(RowPart.note);
    final arrow = childForSlot(RowPart.arrow);
    final measured = <RenderBox, Size>{};
    Size lay(RenderBox box, double width) =>
        measured[box] = size(box, BoxConstraints(maxWidth: width));
    final width = arrow == null
        ? whole
        : whole - lay(arrow, whole).width - _beforeArrow;

    final beside = _beside(width);
    final room = beside ? width - lay(value!, width).width - _between : width;
    final long =
        beside &&
        note != null &&
        note.getMaxIntrinsicWidth(double.infinity) > room * 2;
    final column = [title, if (!beside) ?value, if (!long) ?note];
    var height = -_under;
    for (final box in column) {
      height += _under + lay(box, room).height;
    }
    final head = beside ? math.max(height, measured[value]!.height) : height;
    final words = long ? head + _under + lay(note, width).height : head;

    void at(RenderBox box, double x, double y) {
      final left = _textDirection == TextDirection.rtl
          ? whole - x - measured[box]!.width
          : x;
      (box.parentData! as BoxParentData).offset = Offset(left, y);
    }

    var y = (head - height) / 2;
    for (final box in column) {
      at(box, 0, y);
      y += measured[box]!.height + _under;
    }
    if (beside) {
      final Size(width: wide, height: high) = measured[value]!;
      at(value!, width - wide, (head - high) / 2);
    }
    if (long) at(note, 0, head + _under);
    if (arrow != null) {
      final Size(width: wide, height: high) = measured[arrow]!;
      at(arrow, whole - wide, (head - high) / 2);
    }
    return words;
  }

  @override
  void performLayout() {
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    size = constraints.constrain(
      Size(
        width,
        _place(width, (box, constraints) {
          box.layout(constraints, parentUsesSize: true);
          return box.size;
        }),
      ),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    return constraints.constrain(Size(width, _dryHeight(width)));
  }

  double _dryHeight(double width) =>
      _place(width, (box, constraints) => box.getDryLayout(constraints));

  @override
  double computeMinIntrinsicWidth(double height) => children.fold(
    0,
    (widest, box) => math.max(widest, box.getMinIntrinsicWidth(height)),
  );

  @override
  double computeMaxIntrinsicWidth(double height) {
    double wide(RowPart slot) =>
        childForSlot(slot)?.getMaxIntrinsicWidth(double.infinity) ?? 0;
    final value = wide(RowPart.value), arrow = wide(RowPart.arrow);
    return math.max(
          wide(RowPart.title) + (value == 0 ? 0 : _between + value),
          wide(RowPart.note),
        ) +
        (arrow == 0 ? 0 : _beforeArrow + arrow);
  }

  @override
  double computeMinIntrinsicHeight(double width) => _dryHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _dryHeight(width);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final title = childForSlot(RowPart.title)!;
    final top = (title.parentData! as BoxParentData).offset.dy;
    final line = title.getDistanceToActualBaseline(baseline);
    return line == null ? null : line + top;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final box in children) {
      context.paintChild(
        box,
        (box.parentData! as BoxParentData).offset + offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final box in children) {
      final hit = result.addWithPaintOffset(
        offset: (box.parentData! as BoxParentData).offset,
        position: position,
        hitTest: (result, position) => box.hitTest(result, position: position),
      );
      if (hit) return true;
    }
    return false;
  }
}
