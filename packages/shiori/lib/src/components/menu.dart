import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../tokens.dart';

class ShioriMenuItem {
  const ShioriMenuItem({
    required this.label,
    required this.onSelected,
    this.icon,
    this.glyph,
    this.detail,
    this.checked,
    this.destructive = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onSelected;

  final IconData? icon;

  final Widget? glyph;

  final WidgetBuilder? detail;

  final bool? checked;

  final bool destructive;
  final bool enabled;
}

class ShioriMenuButton extends StatelessWidget {
  const ShioriMenuButton({
    super.key,
    required this.items,
    required this.tooltip,
    this.icon = Symbols.more_vert_rounded,
  });

  final List<ShioriMenuItem?> items;

  final String tooltip;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final entries = _tidy(items);
    final aligned = entries.any(
      (item) => item?.icon != null || item?.glyph != null,
    );
    return ShioriMenuAnchor(
      menuChildren: [
        for (final item in entries)
          if (item == null)
            const Divider(height: ShioriSpace.s8)
          else
            ShioriMenuEntry(item, reserveIcon: aligned),
      ],
      builder: (context, controller, _) => IconButton(
        tooltip: tooltip,
        icon: Icon(icon),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

class ShioriMenuAnchor extends StatelessWidget {
  const ShioriMenuAnchor({
    super.key,
    required this.menuChildren,
    required this.builder,
  });

  final List<Widget> menuChildren;
  final MenuAnchorChildBuilder builder;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    style: MenuStyle(
      backgroundColor: WidgetStatePropertyAll(context.shiori.color.ink3),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      shape: const WidgetStatePropertyAll(_MenuShape()),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: _MenuShape.inset,
          vertical: ShioriSpace.s8,
        ),
      ),
    ),
    alignmentOffset: const Offset(-_MenuShape.inset, 0),
    crossAxisUnconstrained: false,
    menuChildren: menuChildren,
    builder: builder,
  );
}

class _MenuShape extends RoundedRectangleBorder {
  const _MenuShape({super.side})
    : super(
        borderRadius: const BorderRadius.all(Radius.circular(ShioriShape.card)),
      );

  static const inset = ShioriSpace.s8;

  Rect _surface(Rect box) =>
      const EdgeInsets.symmetric(horizontal: inset).deflateRect(box);

  @override
  _MenuShape copyWith({BorderSide? side, BorderRadiusGeometry? borderRadius}) =>
      _MenuShape(side: side ?? this.side);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      super.getInnerPath(_surface(rect), textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      super.getOuterPath(_surface(rect), textDirection: textDirection);
}

List<ShioriMenuItem?> _tidy(List<ShioriMenuItem?> items) {
  final out = <ShioriMenuItem?>[];
  for (final item in items) {
    if (item == null && (out.isEmpty || out.last == null)) continue;
    out.add(item);
  }
  if (out.isNotEmpty && out.last == null) out.removeLast();
  return out;
}

class ShioriMenuEntry extends StatelessWidget {
  const ShioriMenuEntry(this.item, {super.key, this.reserveIcon = false});

  final ShioriMenuItem item;

  final bool reserveIcon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final error = Theme.of(context).colorScheme.error;
    final fg = item.destructive ? error : tokens.color.fg;
    final button = MenuItemButton(
      onPressed: item.enabled ? item.onSelected : null,
      leadingIcon: item.glyph != null
          ? SizedBox.square(dimension: 24, child: Center(child: item.glyph))
          : item.icon != null
          ? Icon(item.icon, color: item.destructive ? error : null)
          : reserveIcon
          ? const SizedBox(width: 24)
          : null,
      trailingIcon: item.checked == null
          ? item.detail == null
                ? null
                : DefaultTextStyle.merge(
                    style: tokens.text.meta.copyWith(
                      color: tokens.color.fgMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    child: Builder(builder: item.detail!),
                  )
          : SizedBox(
              width: ShioriSpace.s24,
              child: item.checked!
                  ? Icon(Symbols.check_rounded, color: tokens.color.accentInk)
                  : null,
            ),
      style: MenuItemButton.styleFrom(
        foregroundColor: fg,
        textStyle: tokens.text.row,
        minimumSize: Size(0, tokens.density.minTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: ShioriSpace.s16,
          vertical: ShioriSpace.s4,
        ),
      ),
      child: Text(item.label),
    );
    return item.checked == null
        ? button
        : Semantics(checked: item.checked, child: button);
  }
}
