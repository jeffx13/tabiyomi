import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:mangayomi/utils/haptics.dart';
import 'package:shiori/shiori.dart';

class DetailHeaderAction extends StatelessWidget {
  const DetailHeaderAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.onLongPress,
    this.active = false,
    this.marks = const [],
    this.figure,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  final VoidCallback? onLongPress;
  final bool active;

  final List<Widget> marks;
  final String? figure;

  static const iconSize = 22.0;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final color = active ? tokens.color.accentInk : tokens.color.fgMuted;
    return InkWell(
      onTap: onPressed,
      onLongPress: onLongPress == null
          ? null
          : () {
              // InkWell only vibrates on long press on Android
              if (defaultTargetPlatform == TargetPlatform.iOS) {
                selectionHaptic();
              }
              onLongPress!();
            },
      onSecondaryTap: onLongPress,
      borderRadius: BorderRadius.circular(ShioriShape.card),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: tokens.density.minTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ShioriSpace.s4,
            vertical: ShioriSpace.s8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: ShioriSpace.s4,
            children: [
              if (marks.isNotEmpty || figure != null)
                SizedBox(
                  height: tokens.scaled(iconSize),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      spacing: ShioriSpace.s4,
                      children: [
                        ...marks,
                        if (figure case final figure?)
                          Text(
                            figure,
                            textScaler: TextScaler.noScaling,
                            style: tokens.text.row.copyWith(
                              color: color,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              else
                Icon(
                  icon,
                  fill: active ? 1 : 0,
                  size: tokens.scaled(iconSize),
                  color: color,
                ),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: WholeText(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: label.contains(' ') ? 2 : 1,
                  style: tokens.text.meta.copyWith(
                    color: active ? tokens.color.fg : color,
                    fontWeight: active ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
