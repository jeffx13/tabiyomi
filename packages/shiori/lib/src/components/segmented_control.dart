import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

class ShioriSegment<T> {
  const ShioriSegment({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

const double _inset = ShioriSpace.s4 - 1;

class ShioriSegmentedControl<T> extends StatelessWidget {
  const ShioriSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
  });

  final List<ShioriSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final motion = ShioriMotion.of(context, ShioriMotion.fast);
    final index = segments.indexWhere((s) => s.value == selected);
    final count = segments.length;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.ink2,
        borderRadius: BorderRadius.circular(ShioriShape.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _inset),
        child: Stack(
          children: [
            if (index >= 0)
              Positioned.fill(
                top: _inset,
                bottom: _inset,
                child: AnimatedAlign(
                  duration: motion,
                  curve: ShioriMotion.standardCurve,
                  alignment: AlignmentDirectional(
                    count == 1 ? 0 : -1 + 2 * index / (count - 1),
                    0,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 1 / count,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.chosen,
                        borderRadius: BorderRadius.circular(ShioriShape.pill),
                      ),
                    ),
                  ),
                ),
              ),
            Row(
              children: [
                for (final segment in segments)
                  Expanded(
                    child: _Segment(
                      segment: segment,
                      selected: segment.value == selected,
                      motion: motion,
                      onTap: () {
                        if (segment.value != selected) {
                          onSelected(segment.value);
                        }
                      },
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Segment<T> extends StatelessWidget {
  const _Segment({
    required this.segment,
    required this.selected,
    required this.motion,
    required this.onTap,
  });

  final ShioriSegment<T> segment;
  final bool selected;
  final Duration motion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final fg = selected ? c.fg : c.fgMuted;
    final height = tokens.density.minTarget - _inset * 2;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: _inset),
        child: Semantics(
          button: true,
          selected: selected,
          inMutuallyExclusiveGroup: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(ShioriShape.pill),
              child: Container(
                constraints: BoxConstraints(
                  minHeight: height,
                  minWidth: height + ShioriSpace.s16,
                ),
                padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s8),
                child: Center(
                  heightFactor: 1,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: ShioriSpace.s4,
                      children: [
                        if (segment.icon != null)
                          Icon(
                            segment.icon,
                            size: tokens.scaled(16),
                            fill: selected ? 1 : 0,
                            color: fg,
                          ),
                        AnimatedDefaultTextStyle(
                          duration: motion,
                          curve: ShioriMotion.standardCurve,
                          style: tokens.text.row.copyWith(
                            color: fg,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                          child: Text(segment.label, maxLines: 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
