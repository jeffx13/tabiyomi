import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:shiori/shiori.dart';

bool shouldShowGestureHint() =>
    !(settingsRepository.current.playerGestureHintSeen ?? false);

void markGestureHintSeen() =>
    settingsRepository.update((s) => s.playerGestureHintSeen = true);

class GestureHintOverlay extends StatelessWidget {
  const GestureHintOverlay({super.key, required this.onDismiss});

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    Widget hint(IconData icon, String text) => Column(
      mainAxisSize: MainAxisSize.min,
      spacing: ShioriSpace.s8,
      children: [
        Icon(icon, color: Colors.white, size: tokens.scaled(32)),
        WholeText(
          text,
          maxLines: 8,
          textAlign: TextAlign.center,
          style: tokens.text.row.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
    Widget row(List<Widget> hints) => Row(
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ShioriSpace.s16,
      children: [for (final hint in hints) Expanded(child: hint)],
    );
    return Semantics(
      button: true,
      label: l10n.got_it,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onDismiss,
        child: ColoredBox(
          // shiori: near black to hide the controls behind
          color: Colors.black87,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ShioriSpace.s16,
                vertical: ShioriSpace.s24,
              ),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.5,
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: row([
                          hint(
                            Symbols.brightness_6_rounded,
                            l10n.gesture_brightness,
                          ),
                          hint(
                            Symbols.touch_app_rounded,
                            l10n.gesture_double_tap_skip,
                          ),
                          hint(Symbols.volume_up_rounded, l10n.gesture_volume),
                        ]),
                      ),
                    ),
                    row([
                      hint(Symbols.swap_horiz_rounded, l10n.gesture_drag_seek),
                      hint(
                        Symbols.speed_rounded,
                        l10n.gesture_long_press_speed,
                      ),
                    ]),
                    const SizedBox(height: ShioriSpace.s24),
                    Text(
                      l10n.tap_to_continue,
                      style: tokens.caption.copyWith(
                        color: Colors.white.withValues(alpha: Alphas.secondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
