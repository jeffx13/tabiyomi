import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../alphas.dart';
import '../tokens.dart';
import 'button.dart';
import 'loading.dart';
import 'menu.dart';

class ShioriThumbnail extends StatelessWidget {
  const ShioriThumbnail({
    super.key,
    required this.child,
    this.height,
    this.width,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;

  final double? height;

  final double? width;
  final VoidCallback? onTap;

  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final h = height ?? tokens.density.rowHeight - ShioriSpace.s8;
    Widget thumb = ClipRRect(
      borderRadius: BorderRadius.circular(ShioriShape.cover),
      child: SizedBox(
        width: width ?? h * coverAspect,
        height: h,
        child: ColoredBox(color: tokens.color.ink2, child: child),
      ),
    );
    if (onTap != null) {
      thumb = Semantics(
        button: true,
        label: semanticLabel,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(ShioriShape.cover),
          child: thumb,
        ),
      );
    }
    return thumb;
  }
}

double rowEnd(Widget? trailing) => switch (trailing) {
  IconButton() || ShioriMenuButton() => ShioriSpace.s4,
  ShioriButton(variant: ShioriButtonVariant.quiet) => 0,
  Row(:final children) when children.isNotEmpty => rowEnd(children.last),
  _ => ShioriSpace.s16,
};

class ShioriListRow extends StatelessWidget {
  const ShioriListRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.subtitleIcon,
    this.subtitleEnd,
    this.detail,
    this.progress,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.dimmed = false,
    this.selected = false,
    this.titleMaxLines = 1,
  });

  final Widget? leading;
  final String title;

  final String? subtitle;

  final IconData? subtitleIcon;

  final String? subtitleEnd;

  final String? detail;

  final double? progress;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final bool dimmed;
  final bool selected;
  final int titleMaxLines;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    final titleColor = dimmed ? c.fgMuted : c.fg;
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: tokens.density.rowHeight),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          leading == null ? ShioriSpace.s16 : 0,
          ShioriSpace.s4,
          rowEnd(trailing),
          ShioriSpace.s4,
        ),
        child: Row(
          children: [
            if (leading != null)
              _Reach(
                padding: const EdgeInsetsDirectional.only(
                  start: ShioriSpace.s16,
                  end: ShioriSpace.s12,
                ).resolve(Directionality.of(context)),
                child: leading,
              ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: detail == null ? 0 : ShioriSpace.s4,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      title,
                      maxLines: titleMaxLines,
                      overflow: TextOverflow.ellipsis,
                      style: tokens.text.row.copyWith(color: titleColor),
                    ),
                    for (final (icon, line, end) in [
                      if (subtitle != null)
                        (subtitleIcon, subtitle!, subtitleEnd),
                      if (detail != null) (null, detail!, null),
                    ])
                      if (line.isNotEmpty)
                        _line(
                          icon,
                          line,
                          end,
                          tokens.text.meta,
                          c.fgMuted,
                          scaler: MediaQuery.textScalerOf(context),
                        ),
                    if (progress case final progress?)
                      Padding(
                        padding: const EdgeInsets.only(top: ShioriSpace.s4),
                        child: ShioriProgressBar(value: progress, height: 3),
                      ),
                  ],
                ),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: ShioriSpace.s12),
              trailing!,
            ],
          ],
        ),
      ),
    );
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? c.chosen : Colors.transparent,
        child: onTap == null && onLongPress == null && onSecondaryTap == null
            ? content
            : InkWell(
                onTap: onTap,
                onLongPress: onLongPress,
                onSecondaryTap: onSecondaryTap,
                child: content,
              ),
      ),
    );
  }

  Widget _line(
    IconData? icon,
    String line,
    String? end,
    TextStyle style,
    Color color, {
    required TextScaler scaler,
  }) {
    final text = Text(
      line,
      maxLines: scaler.scale(10) >= 13 ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: style.copyWith(color: color),
    );
    if (end == null && icon == null) return text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: icon == null
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (icon != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s4),
            child: Text.rich(
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(icon, size: style.fontSize, color: color),
              ),
              style: style,
            ),
          ),
        Flexible(child: text),
        if (end != null)
          Text(end, maxLines: 1, style: style.copyWith(color: color)),
      ],
    );
  }
}

class _Reach extends Padding {
  const _Reach({required super.padding, super.child});

  @override
  RenderPadding createRenderObject(BuildContext context) =>
      _RenderReach(padding: padding);
}

class _RenderReach extends RenderPadding {
  _RenderReach({required super.padding});

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child!;
    final left = (child.parentData! as BoxParentData).offset.dx;
    final right = math.max(left, left + child.size.width - 1);
    return super.hitTestChildren(
      result,
      position: Offset(position.dx.clamp(left, right), position.dy),
    );
  }
}
