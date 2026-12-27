import 'package:material_ui/material_ui.dart';

import '../tokens.dart';
import 'edge_fade.dart';

class ShioriTabBar extends StatelessWidget implements PreferredSizeWidget {
  const ShioriTabBar({
    super.key,
    required this.tabs,
    this.controller,
    this.onTap,
  });

  final List<Widget> tabs;

  final TabController? controller;
  final ValueChanged<int>? onTap;

  static const double _halfGap = ShioriSpace.s12;

  @override
  Size get preferredSize => const Size.fromHeight(kTextTabBarHeight);

  @override
  Widget build(BuildContext context) => EdgeFade(
    child: TabBar(
      controller: controller,
      onTap: onTap,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s16 - _halfGap,
      ),
      labelPadding: const EdgeInsets.symmetric(horizontal: _halfGap),
      tabs: tabs,
    ),
  );
}

@immutable
class ShioriTabLine extends Decoration {
  const ShioriTabLine({required this.color});

  static const double thickness = 2.5;

  final Color color;
  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _LinePainter(this);

  @override
  bool operator ==(Object other) =>
      other is ShioriTabLine && other.color == color;

  @override
  int get hashCode => color.hashCode;
}

class _LinePainter extends BoxPainter {
  _LinePainter(this.line);

  final ShioriTabLine line;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null || size.isEmpty) return;
    final box = offset & size;
    canvas.drawRRect(
      RRect.fromLTRBR(
        box.left,
        box.bottom - ShioriSpace.s4 - ShioriTabLine.thickness,
        box.right,
        box.bottom - ShioriSpace.s4,
        Radius.circular(ShioriTabLine.thickness / 2),
      ),
      Paint()..color = line.color,
    );
  }
}
