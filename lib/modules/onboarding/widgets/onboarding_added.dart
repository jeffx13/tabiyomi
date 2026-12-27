import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class OnboardingAdded extends StatefulWidget {
  const OnboardingAdded({
    super.key,
    required this.title,
    this.subtitle,
    this.titles = const [],
    this.busy = false,
    this.warn = false,
    required this.onRemove,
  });

  final String title;
  final String? subtitle;

  final List<String> titles;

  final bool busy;

  final bool warn;
  final VoidCallback onRemove;

  @override
  State<OnboardingAdded> createState() => _OnboardingAddedState();
}

class _OnboardingAddedState extends State<OnboardingAdded> {
  static const _few = 3;

  static const _many = 40;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final c = context.shiori.color;
    final titles = widget.titles;
    final more = titles.length > _few + 1;
    final shown = titles.take(
      !more
          ? titles.length
          : _expanded
          ? _many
          : _few,
    );
    final hidden = titles.length - shown.length;
    return ShioriSettingRow(
      leading: widget.busy
          ? const ShioriLoading.inline()
          : Icon(
              widget.warn
                  ? Symbols.error_rounded
                  : Symbols.check_circle_rounded,
              fill: 1,
              color: widget.warn ? c.error.foreground : c.accentInk,
            ),
      title: widget.title,
      subtitle: [
        ?widget.subtitle,
        if (titles.isNotEmpty)
          [shown.join(' · '), if (hidden > 0) '+$hidden'].join('  '),
      ].join('\n'),
      arrow: false,
      onTap: more ? () => setState(() => _expanded = !_expanded) : null,
      trailing: IconButton(
        tooltip: context.l10n.remove,
        icon: const Icon(Symbols.close_rounded),
        onPressed: widget.onRemove,
      ),
    );
  }
}
