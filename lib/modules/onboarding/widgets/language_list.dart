import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

class OnboardingLanguageList extends ConsumerStatefulWidget {
  const OnboardingLanguageList({super.key, required this.maxHeight});

  final double maxHeight;

  @override
  ConsumerState<OnboardingLanguageList> createState() =>
      _OnboardingLanguageListState();
}

class _OnboardingLanguageListState
    extends ConsumerState<OnboardingLanguageList> {
  final _chosen = GlobalKey();

  @override
  void initState() {
    super.initState();
    _showChosen();
  }

  void _showChosen() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _chosen.currentContext;
      if (row == null) return;
      final position = Scrollable.of(row).position;
      final object = row.findRenderObject()!;
      final viewport = RenderAbstractViewport.of(object);
      if (position.pixels <= viewport.getOffsetToReveal(object, 0).offset &&
          position.pixels >= viewport.getOffsetToReveal(object, 1).offset) {
        return;
      }
      position.ensureVisible(object, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(l10nLocaleStateProvider, (_, _) => _showChosen());
    final tokens = context.shiori;
    final c = tokens.color;
    final current = ref.watch(l10nLocaleStateProvider);
    final locales = [...AppLocalizations.supportedLocales]
      ..sort(
        (a, b) => languageName(context, a.toLanguageTag())
            .toLowerCase()
            .compareTo(languageName(context, b.toLanguageTag()).toLowerCase()),
      );
    bool isCurrent(Locale l) =>
        l.languageCode == current.languageCode &&
        (l.countryCode ?? '') == (current.countryCode ?? '');
    final row = tokens.density.rowHeight;
    final rows = (widget.maxHeight - ShioriSpace.s4) / row;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: ShioriSpace.s4 + ((rows - 0.5).floor() + 0.5) * row,
      ),
      child: Material(
        color: c.ink2,
        borderRadius: BorderRadius.circular(ShioriShape.card),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final locale in locales)
                ListTile(
                  key: isCurrent(locale) ? _chosen : null,
                  autofocus: isTv && isCurrent(locale),
                  selected: isCurrent(locale),
                  title: Text(
                    languageName(context, locale.toLanguageTag()),
                    style: tokens.text.row.copyWith(
                      color: c.fg,
                      fontWeight: isCurrent(locale)
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                  trailing: isCurrent(locale)
                      ? Icon(Symbols.check_rounded, color: c.accentInk)
                      : null,
                  onTap: () => ref
                      .read(l10nLocaleStateProvider.notifier)
                      .setLocale(locale),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
