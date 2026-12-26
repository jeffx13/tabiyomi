import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/player/widgets/player_overlay_surface.dart';
import 'package:shiori/shiori.dart';
import 'package:media_kit_video/media_kit_video_controls/src/controls/extensions/duration.dart';

Widget seekIndicatorTextWidget(
  Duration duration,
  Duration currentPosition, {
  String? instead,
}) {
  final sign = duration.isNegative ? '-' : '+';
  return Builder(
    builder: (ctx) => PlayerOverlaySurface(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s24,
        vertical: ShioriSpace.s8,
      ),
      child: instead != null
          ? Text(instead)
          : Text.rich(
              TextSpan(
                text: (currentPosition + duration).label(),
                children: [
                  TextSpan(
                    text: '  $sign${duration.label()}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: Alphas.secondary),
                    ),
                  ),
                ],
              ),
              // LTR, or Arabic puts the sign after the time
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: ctx.shiori.text.seriesTitle.fontSize),
            ),
    ),
  );
}
