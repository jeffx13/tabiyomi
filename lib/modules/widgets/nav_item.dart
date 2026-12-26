import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:mangayomi/providers/tab_bar_style_provider.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

const tabNameMaxScale = 1.5;

const tabCapsuleMargin = 20.0;

const tabCapsuleMaxWidth = 480.0;

TextStyle _nameStyle(BuildContext context) =>
    context.shiori.text.meta.copyWith(height: 1.25);

double _nameGrowth(BuildContext context) {
  final style = _nameStyle(context);
  final size = style.fontSize!;
  final scaled = MediaQuery.textScalerOf(context)
      .clamp(maxScaleFactor: tabNameMaxScale)
      .scale(size);
  return math.max(0, scaled - size) * style.height!;
}

double tabCapsuleGap(BuildContext context) =>
    isIOS ? 22 : MediaQuery.paddingOf(context).bottom + 8;

double tabBarHeight(BuildContext context, TabBarStyle style) {
  final inset = MediaQuery.paddingOf(context).bottom;
  return switch (style) {
    TabBarStyle.glass => 64 + _nameGrowth(context) + tabCapsuleGap(context),
    TabBarStyle.plain => (isIOS ? 50 : 64) + _nameGrowth(context) + inset,
    TabBarStyle.small => 40 + math.max(0, inset - 8),
  };
}

class NavItem extends StatelessWidget {
  const NavItem({
    super.key,
    required this.destination,
    required this.selected,
    required this.index,
    required this.count,
    required this.onTap,
    this.named = true,
    this.onGlass = false,
    this.padding = EdgeInsets.zero,
  });

  final NavigationDestination destination;
  final bool selected;
  final int index, count;
  final VoidCallback onTap;
  final bool named, onGlass;

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.shiori.color;
    final color = selected || onGlass ? c.fg : c.fgMuted;
    Widget icon = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: IconTheme.merge(
        data: IconThemeData(size: 24, color: color),
        child: selected
            ? destination.selectedIcon ?? destination.icon
            : destination.icon,
      ),
    );
    if (!onGlass) {
      icon = AnimatedContainer(
        duration: ShioriMotion.of(context, ShioriMotion.standard),
        curve: ShioriMotion.standardCurve,
        width: named ? 60 : 56,
        height: 30,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: selected ? c.chosen : c.chosen.withValues(alpha: 0),
          shape: const StadiumBorder(),
        ),
        child: icon,
      );
    }
    Widget item = Semantics(
      label: destination.label,
      hint: MaterialLocalizations.of(context)
          .tabLabel(tabIndex: index + 1, tabCount: count),
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        splashFactory: onGlass ? NoSplash.splashFactory : null,
        highlightColor: onGlass ? Colors.transparent : null,
        child: Padding(
          padding: padding,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                if (named) ...[
                  const SizedBox(height: 2),
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: WholeText(
                        destination.label,
                        style: _nameStyle(context).copyWith(
                          color: color,
                          fontWeight: selected ? FontWeight.w700 : null,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    final hint = destination.tooltip ?? '';
    final tip = hint.isNotEmpty ? hint : (named ? null : destination.label);
    if (tip != null) {
      item = Tooltip(
        message: tip,
        excludeFromSemantics: tip == destination.label,
        child: item,
      );
    }
    return item;
  }
}
