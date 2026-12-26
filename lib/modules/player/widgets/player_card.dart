import 'package:mangayomi/modules/player/widgets/over_video.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class PlayerCard extends StatelessWidget {
  const PlayerCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final low = isSideways(MediaQuery.sizeOf(context));
    return Align(
      alignment: low ? const Alignment(0, -0.5) : Alignment.center,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: low ? 560 : 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(ShioriSpace.s24),
          child: OverVideo(
            child: Material(
              color: context.shiori.color.ink1,
              borderRadius: BorderRadius.circular(ShioriShape.card),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
