import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/core/app_layers.dart';
import 'package:mangayomi/modules/onboarding/onboarding_screen.dart';
import 'package:mangayomi/modules/onboarding/providers/onboarding_state_provider.dart';
import 'package:mangayomi/modules/player/anime_player_view.dart';
import 'package:mangayomi/modules/settings/general/providers/memory_probe_provider.dart';
import 'package:mangayomi/modules/settings/security/app_lock_screen.dart';
import 'package:mangayomi/modules/widgets/app_glass.dart';
import 'package:mangayomi/modules/widgets/app_ui_scale.dart';
import 'package:mangayomi/modules/widgets/desktop_keys.dart';
import 'package:mangayomi/modules/widgets/memory_overlay.dart';
import 'package:mangayomi/providers/app_ui_scale_state_provider.dart';
import 'package:mangayomi/providers/security_state_provider.dart';
import 'package:mangayomi/utils/legacy_material.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';

class AppFrame extends ConsumerWidget {
  const AppFrame({
    super.key,
    required this.router,
    required this.obscured,
    required this.onUnlocked,
    required this.child,
  });

  final GoRouter router;

  final bool obscured;

  final VoidCallback onUnlocked;

  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget content = child ?? const SizedBox.shrink();
    final onboarding = !ref.watch(onboardingCompletedStateProvider);
    content = AnimatedSwitcher(
      // shiori: the first run's hand-off, slower than any motion token
      duration: const Duration(milliseconds: 380),
      switchInCurve: const Interval(0.35, 1, curve: Curves.easeOut),
      switchOutCurve: const Interval(0, 0.5, curve: Curves.easeIn),
      child: onboarding
          ? const OnboardingScreen()
          : KeyedSubtree(key: const ValueKey('app'), child: content),
    );
    content = ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: content,
    );
    // TV text fields eat Up/Down and trap the remote
    if (isTv) {
      content = Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
            TraversalDirection.down,
          ),
          SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
            TraversalDirection.up,
          ),
        },
        child: content,
      );
    }
    final scaledChild = AppUiScale(
      scale: ref.watch(appUiScaleStateProvider),
      child: content,
    );
    // bot_toast and others still need the old built-in Material library
    final base = LegacyMaterialBridge(child: MessageHost(child: scaledChild));
    final withBackHandler = !isMobile
        ? DesktopKeys(router: router, child: base)
        : base;

    final locked = ref.watch(appLockedProvider);
    final layers = AppLayers(
      app: withBackHandler,
      outOfSight: const KeptPlayer(),
      appInert: locked,
      covers: [
        if (locked)
          AppLockScreen(
            key: const ValueKey(AppLockScreen),
            onUnlocked: onUnlocked,
          ),
        if (ref.watch(memoryOverlayVisibleProvider))
          MemoryOverlay(
            key: const ValueKey(MemoryOverlay),
            probe: ref.read(memoryProbeProvider),
            onClose: () =>
                ref.read(memoryOverlayVisibleProvider.notifier).set(false),
          ),
        // Must be topmost to hide the app in the app switcher
        if (obscured &&
            (ref.watch(secureScreenOnProvider) ||
                ref.watch(appLockEnabledStateProvider)))
          ColoredBox(
            key: const ValueKey('secure screen cover'),
            color: Theme.of(context).scaffoldBackgroundColor,
          ),
      ],
    );
    return AppGlass(child: layers);
  }
}
