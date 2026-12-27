import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/modules/more/widgets/incognito.dart';
import 'package:mangayomi/providers/downloaded_only_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:shiori/shiori.dart';

class DownloadedOnlyBar extends StatelessWidget {
  const DownloadedOnlyBar({super.key, required this.downloadedOnly});

  final bool downloadedOnly;

  @override
  Widget build(BuildContext context) => _ModeBar(
    visible: downloadedOnly,
    fill: context.shiori.color.fgMuted,
    label: context.l10n.downloaded_only,
    set: _setDownloadedOnly,
  );
}

void _setDownloadedOnly(ProviderContainer container, bool on) =>
    container.read(downloadedOnlyStateProvider.notifier).setDownloadedOnly(on);

void endDownloadedOnly(BuildContext context) =>
    _end(context, context.l10n.downloaded_only, _setDownloadedOnly);

void _end(
  BuildContext context,
  String label,
  void Function(ProviderContainer container, bool on) set,
) {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = context.l10n;
  set(container, false);
  botToast(
    l10n.mode_turned_off(label),
    actions: [ShioriToastAction(l10n.undo, () => set(container, true))],
  );
}

class IncognitoModeBar extends StatelessWidget {
  const IncognitoModeBar({super.key, required this.incognitoMode});

  final bool incognitoMode;

  @override
  Widget build(BuildContext context) => _ModeBar(
    visible: incognitoMode,
    fill: context.shiori.color.accentInk,
    label: context.l10n.incognito_mode,
    set: setIncognito,
  );
}

class _ModeBar extends StatelessWidget {
  const _ModeBar({
    required this.visible,
    required this.fill,
    required this.label,
    required this.set,
  });

  final bool visible;
  final Color fill;
  final String label;

  final void Function(ProviderContainer container, bool on) set;

  @override
  Widget build(BuildContext context) {
    final onFill = ShioriColors.onFill(fill);
    final bar = Material(
      child: AnimatedContainer(
        height: visible
            ? MediaQuery.paddingOf(context).top +
                  2 * ShioriSpace.s8 +
                  MediaQuery.textScalerOf(context).scale(20)
            : 0,
        curve: Curves.easeIn,
        duration: ShioriMotion.fast,
        color: fill,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: visible ? () => _end(context, label, set) : null,
                child: Padding(
                  padding: const EdgeInsets.all(ShioriSpace.s8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: ShioriSpace.s8,
                    children: [
                      Text(label, style: TextStyle(color: onFill)),
                      Icon(
                        Symbols.close_rounded,
                        size: ShioriSpace.s16,
                        color: onFill,
                        semanticLabel: context.l10n.close,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (!visible) return bar;
    final darkIcons = onFill.computeLuminance() < 0.5;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkIcons
          ? SystemUiOverlayStyle.dark.copyWith(
              statusBarColor: Colors.transparent,
            )
          : SystemUiOverlayStyle.light.copyWith(
              statusBarColor: Colors.transparent,
            ),
      child: bar,
    );
  }
}
