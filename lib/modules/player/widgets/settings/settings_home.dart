import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import 'package:mangayomi/modules/player/widgets/settings/settings_drilldown.dart';

class SettingsHome extends StatelessWidget {
  const SettingsHome({
    super.key,
    required this.entries,
    required this.onOpen,
    required this.onAll,
    this.all = false,
  });

  final List<DrilldownSection> entries;
  final ValueChanged<int> onOpen;
  final VoidCallback onAll;
  final bool all;

  @override
  Widget build(BuildContext context) {
    List<int> where(bool Function(DrilldownSection entry) test) => [
      for (var i = 0; i < entries.length; i++)
        if (test(entries[i])) i,
    ];
    final featured = where((e) => e.featured);
    final rows = where((e) => !e.featured && !e.more);
    final more = where((e) => e.more);
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final across = featured.length <= 5 && !large
        ? featured.length
        : (featured.length / (featured.length / (large ? 3 : 4)).ceil()).ceil();
    Widget row(int i) =>
        _Row(entry: entries[i], onTap: () => onOpen(i), key: ValueKey(i));
    if (all) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [for (final i in more) row(i)],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (featured.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ShioriSpace.s12,
              ShioriSpace.s8,
              ShioriSpace.s12,
              ShioriSpace.s12,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: ShioriSpace.s12,
              children: [
                for (var r = 0; r < featured.length; r += across)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: ShioriSpace.s4,
                    children: [
                      for (var i = r; i < r + across; i++)
                        Expanded(
                          child: i < featured.length
                              ? _Button(
                                  entry: entries[featured[i]],
                                  onTap: () => onOpen(featured[i]),
                                )
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        for (final i in rows) row(i),
        if (more.length == 1)
          row(more.single)
        else if (more.isNotEmpty) ...[
          const Divider(
            height: 1,
            indent: ShioriSpace.s16,
            endIndent: ShioriSpace.s16,
          ),
          ShioriSettingRow(
            icon: Symbols.more_horiz_rounded,
            title: context.l10n.more_settings,
            subtitle: [for (final i in more) entries[i].label].join(', '),
            arrow: true,
            onTap: onAll,
          ),
        ],
      ],
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({required this.entry, required this.onTap});

  final DrilldownSection entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(ShioriShape.card),
          onTap: onTap,
          child: Column(
            children: [
              Container(
                width: tokens.scaled(52),
                height: tokens.scaled(52),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.ink3,
                  shape: BoxShape.circle,
                ),
                child: IconTheme.merge(
                  data: IconThemeData(size: tokens.scaled(24), color: c.fg),
                  child: entry.glyph ?? Icon(entry.icon),
                ),
              ),
              const SizedBox(height: ShioriSpace.s8),
              WholeText(
                entry.shortLabel ?? entry.label,
                style: tokens.text.meta.copyWith(
                  color: c.fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (entry.value case final value?)
                value(
                  context,
                  (text) => FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.textScalerOf(context)
                            .scale(ShioriSpace.s48 * 2),
                      ),
                      child: Text(
                        text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        // Right to left would show 1× as ×1
                        textDirection: text.startsWith(RegExp(r'\d'))
                            ? TextDirection.ltr
                            : null,
                        style: tokens.caption,
                      ),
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

class _Row extends StatelessWidget {
  const _Row({super.key, required this.entry, required this.onTap});

  final DrilldownSection entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final toggle = entry.toggle;
    if (toggle != null) {
      return ValueListenableBuilder<bool>(
        valueListenable: toggle,
        builder: (context, on, _) => ShioriSwitchRow(
          icon: entry.icon,
          title: entry.label,
          value: on,
          onChanged: entry.onToggle,
        ),
      );
    }
    Widget row(String value) => ShioriSettingRow(
      icon: entry.icon,
      title: entry.label,
      value: value,
      arrow: entry.contentBuilder != null || entry.leads ? true : null,
      onTap: onTap,
    );
    return entry.value?.call(context, row) ?? row('');
  }
}
