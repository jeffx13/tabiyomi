import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/modules/more/widgets/incognito.dart';
import 'package:mangayomi/providers/downloaded_only_state_provider.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';

void _setDownloadedOnly(ProviderContainer container, bool on) =>
    container.read(downloadedOnlyStateProvider.notifier).setDownloadedOnly(on);

void endDownloadedOnly(BuildContext context) =>
    _end(context, context.l10n.downloaded_only, _setDownloadedOnly);

void _end(
  BuildContext context,
  String name,
  void Function(ProviderContainer container, bool on) set,
) {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = context.l10n;
  set(container, false);
  botToast(
    l10n.mode_turned_off(name),
    actions: [ShioriToastAction(l10n.undo, () => set(container, true))],
  );
}

class UnderModePills extends ConsumerWidget {
  const UnderModePills({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (context.getInheritedWidgetOfExactType<_HasModePills>() != null) {
      return child;
    }
    final downloadedOnly = ref.watch(downloadedOnlyStateProvider);
    final incognito = ref.watch(incognitoModeStateProvider);
    return _HasModePills(
      child: Column(
        children: [
          ModePills(downloadedOnly: downloadedOnly, incognito: incognito),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: downloadedOnly || incognito,
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class _HasModePills extends InheritedWidget {
  const _HasModePills({required super.child});

  @override
  bool updateShouldNotify(_HasModePills oldWidget) => false;
}

class ModePills extends StatelessWidget {
  const ModePills({
    super.key,
    required this.downloadedOnly,
    required this.incognito,
  });

  final bool downloadedOnly;
  final bool incognito;

  @override
  Widget build(BuildContext context) {
    final any = downloadedOnly || incognito;
    final padding = MediaQuery.paddingOf(context);
    final dark = Theme.brightnessOf(context) == Brightness.dark;
    final line = Material(
      color: context.shiori.color.ink0,
      child: Padding(
        padding: any
            ? EdgeInsets.fromLTRB(padding.left, padding.top, padding.right, 0)
            : EdgeInsets.zero,
        child: AnimatedSize(
          duration: ShioriMotion.of(context, ShioriMotion.fast),
          curve: ShioriMotion.standardCurve,
          alignment: Alignment.topCenter,
          child: any
              ? Center(
                  heightFactor: 1,
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      if (downloadedOnly)
                        _ModePill(
                          icon: Symbols.cloud_off_rounded,
                          label: context.l10n.downloaded_only,
                          onTap: () => endDownloadedOnly(context),
                        ),
                      if (incognito)
                        _ModePill(
                          icon: Symbols.eyeglasses_rounded,
                          label: context.l10n.incognito,
                          onTap: () => _end(
                            context,
                            context.l10n.incognito_mode,
                            setIncognito,
                          ),
                        ),
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ),
    );
    if (!any) return line;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      child: line,
    );
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.all(ShioriSpace.s4),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: c.ink3,
              shape: const StadiumBorder(),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ShioriSpace.s12,
                vertical: ShioriSpace.s4,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: ShioriSpace.s8,
                children: [
                  Icon(icon, size: ShioriSpace.s16, color: c.fgMuted),
                  Flexible(
                    child: Text(
                      label,
                      style: tokens.text.meta.copyWith(
                        color: c.fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    Symbols.close_rounded,
                    size: ShioriSpace.s16,
                    color: c.fgMuted,
                    semanticLabel: context.l10n.close,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
