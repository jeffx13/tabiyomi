import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/theme_provider.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class PlayerPanel extends ConsumerWidget {
  const PlayerPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(
      ShioriSpace.s12,
      ShioriSpace.s8,
      ShioriSpace.s12,
      ShioriSpace.s4,
    ),
    this.maxWidth = 960,
    this.opacity = 1,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double maxWidth;

  final double opacity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isTv) {
      return ShioriOverlayPanel(
        padding: padding,
        maxWidth: maxWidth,
        child: child,
      );
    }
    return Theme(
      data: ref.watch(darkThemeProvider),
      child: Builder(
        builder: (context) => Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // The glass clips and would cut the timeline bubble
                Positioned.fill(
                  child: ShioriGlass(
                    opacity: opacity,
                    child: const SizedBox.expand(),
                  ),
                ),
                Opacity(
                  opacity: opacity,
                  child: IconTheme.merge(
                    data: const IconThemeData(color: Colors.white),
                    child: DefaultTextStyle.merge(
                      style: context.shiori.text.meta.copyWith(
                        color: Colors.white,
                      ),
                      child: Padding(padding: padding, child: child),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
