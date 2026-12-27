import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

class OnboardingStepDots extends StatelessWidget {
  const OnboardingStepDots({
    super.key,
    required this.steps,
    required this.current,
    required this.duration,
  });

  final int steps;
  final int current;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < steps; i++)
          AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: ShioriSpace.s4),
            height: 6,
            width: i == current ? 20 : 6,
            decoration: BoxDecoration(
              color: i == current
                  ? scheme.primary
                  : scheme.onSurfaceVariant.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(ShioriShape.badge),
            ),
          ),
      ],
    );
  }
}

class OnboardingRestore extends StatelessWidget {
  const OnboardingRestore({
    super.key,
    required this.onRestore,
    required this.onPair,
  });

  final VoidCallback onRestore;
  final VoidCallback onPair;

  @override
  Widget build(BuildContext context) {
    final l10n = l10nLocalizations(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ShioriSpace.s16,
            vertical: ShioriSpace.s4,
          ),
          child: Text(
            l10n.onboarding_coming_from,
            style: context.shiori.caption,
          ),
        ),
        ShioriSettingRow(
          icon: Symbols.restore_rounded,
          title: l10n.onboarding_restore,
          arrow: true,
          onTap: onRestore,
        ),
        ShioriSettingRow(
          icon: Symbols.qr_code_scanner_rounded,
          title: l10n.onboarding_pair,
          arrow: true,
          onTap: onPair,
        ),
      ],
    );
  }
}
