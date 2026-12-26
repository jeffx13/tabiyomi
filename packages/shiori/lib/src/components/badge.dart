import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

enum ShioriStatusKind {
  unread,
  downloaded,
  read,
  offline,
  completed,
  newChapter,
  error,
}

extension on ShioriColors {
  ShioriStatus pairFor(ShioriStatusKind kind) => switch (kind) {
    ShioriStatusKind.unread => unread,
    ShioriStatusKind.downloaded => downloaded,
    ShioriStatusKind.read => read,
    ShioriStatusKind.offline => offline,
    ShioriStatusKind.completed => completed,
    ShioriStatusKind.newChapter => newChapter,
    ShioriStatusKind.error => error,
  };
}

class ShioriBadge extends StatelessWidget {
  const ShioriBadge(
    this.count, {
    super.key,
    this.kind = ShioriStatusKind.unread,
  });

  final int count;
  final ShioriStatusKind kind;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final tokens = context.shiori;
    final pair = tokens.color.pairFor(kind);
    final label = count > 999 ? '999+' : '$count';
    return Semantics(
      container: true,
      label: label,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: pair.background,
          borderRadius: BorderRadius.circular(ShioriShape.badge),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ShioriSpace.s4,
            vertical: 1,
          ),
          child: Text(
            label,
            style: tokens.text.badge.copyWith(color: pair.foreground),
          ),
        ),
      ),
    );
  }
}

class ShioriStatusChip extends StatelessWidget {
  const ShioriStatusChip({
    super.key,
    required this.kind,
    required this.label,
    this.icon,
  });

  final ShioriStatusKind kind;
  final String label;

  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final pair = tokens.color.pairFor(kind);
    final style = tokens.text.meta.copyWith(
      color: pair.foreground,
      fontWeight: FontWeight.w700,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: pair.background,
        borderRadius: BorderRadius.circular(ShioriShape.badge),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ShioriSpace.s8,
          vertical: ShioriSpace.s4,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: ShioriSpace.s4,
          children: [
            if (icon != null)
              Icon(icon, size: style.fontSize, color: pair.foreground),
            Flexible(
              child: Text(label, style: style, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}
