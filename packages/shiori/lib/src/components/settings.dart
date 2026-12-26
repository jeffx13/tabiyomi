import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../alphas.dart';
import '../tokens.dart';
import 'choice.dart';
import 'list_row.dart' show rowEnd;
import 'row_words.dart';
import 'section_header.dart';
import 'setting_changes.dart';

class ShioriSettingsGroup extends StatelessWidget {
  const ShioriSettingsGroup({
    super.key,
    this.title,
    required this.children,
    this.footer,
  });

  final String? title;
  final List<Widget> children;

  final String? footer;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return Padding(
      padding: const EdgeInsets.only(bottom: ShioriSpace.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ShioriSpace.s16,
                ShioriSpace.s16,
                ShioriSpace.s16,
                ShioriSpace.s4,
              ),
              child: ShioriGroupLabel(title!, maxLines: 2),
            ),
          ...children,
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ShioriSpace.s16,
                ShioriSpace.s4,
                ShioriSpace.s16,
                0,
              ),
              child: Text(
                footer!,
                style: tokens.text.meta.copyWith(color: tokens.color.fgMuted),
              ),
            ),
        ],
      ),
    );
  }
}

class ShioriSettingRow extends StatefulWidget {
  const ShioriSettingRow({
    super.key,
    required this.title,
    this.subtitle,
    this.value,
    this.icon,
    this.leading,
    this.trailing,
    this.arrow,
    this.onTap,
    this.enabled = true,
    this.destructive = false,
    this.autofocus = false,
  });

  final String title;

  final String? subtitle;

  final String? value;

  final bool? arrow;

  final IconData? icon;

  final Widget? leading;

  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  final bool destructive;

  final bool autofocus;

  @override
  State<ShioriSettingRow> createState() => _ShioriSettingRowState();
}

class _ShioriSettingRowState extends State<ShioriSettingRow> {
  bool _tapped = false;

  @override
  void didUpdateWidget(ShioriSettingRow old) {
    super.didUpdateWidget(old);
    if (widget.title != old.title) {
      _tapped = false;
    } else if (_tapped &&
        !widget.destructive &&
        widget.arrow != false &&
        (widget.value != old.value || widget.subtitle != old.subtitle)) {
      _tapped = false;
      final tell = ShioriSettingChanges.of(context);
      final title = widget.title;
      // After the build: the listener must not rebuild during it
      WidgetsBinding.instance.addPostFrameCallback((_) => tell?.call(title));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Depend here so didUpdateWidget can read it
    ShioriSettingChanges.of(context);
    final ShioriSettingRow(
      :title,
      :subtitle,
      :icon,
      :leading,
      :trailing,
      :enabled,
      :destructive,
      :autofocus,
    ) = widget;
    final onTap = widget.onTap;
    final tokens = context.shiori;
    final scheme = Theme.of(context).colorScheme;
    final error = destructive ? scheme.error : null;
    final value = widget.value ?? '';
    final arrow =
        trailing == null && (widget.arrow ?? value.isNotEmpty && onTap != null);
    final lead = leading ?? _leading(icon, error);
    return _Surface(
      ListTile(
        autofocus: autofocus,
        enabled: enabled,
        horizontalTitleGap: arrow ? ShioriSpace.s4 : null,
        leading: lead == null
            ? null
            : Padding(
                padding: EdgeInsetsDirectional.only(
                  end: arrow ? ShioriSpace.s12 : 0,
                ),
                child: lead,
              ),
        title: _words(
          tokens,
          title: Text(title, style: TextStyle(color: error)),
          value: value,
          note: subtitle,
          enabled: enabled,
        ),
        trailing: arrow ? const ShioriRowArrow() : trailing,
        contentPadding: EdgeInsetsDirectional.only(
          start: ShioriSpace.s16,
          end: rowEnd(trailing),
        ),
        minTileHeight: tokens.density.rowHeight,
        onTap: onTap == null
            ? null
            : () {
                _tapped = true;
                onTap();
              },
      ),
    );
  }
}

class ShioriRowArrow extends StatelessWidget {
  const ShioriRowArrow({super.key});

  @override
  Widget build(BuildContext context) => Icon(
    Symbols.chevron_right_rounded,
    size: context.shiori.scaled(20),
    color: Theme.of(context).colorScheme.outline,
  );
}

class ShioriSwitchRow extends StatelessWidget {
  const ShioriSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    required this.value,
    required this.onChanged,
    this.autofocus = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool value;
  final bool autofocus;

  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final words = _words(
      tokens,
      title: Text(title),
      note: subtitle,
      enabled: onChanged != null,
    );
    final tell = ShioriSettingChanges.of(context);
    final changed = onChanged;
    final ValueChanged<bool>? told = changed == null
        ? null
        : (on) {
            tell?.call(title);
            changed(on);
          };
    if (tokens.density == ShioriDensity.tv) {
      return _Surface(
        MergeSemantics(
          child: Semantics(
            toggled: value,
            child: ListTile(
              autofocus: autofocus,
              enabled: told != null,
              leading: _leading(icon),
              title: words,
              minTileHeight: tokens.density.rowHeight,
              onTap: told == null ? null : () => told(!value),
              trailing: ExcludeFocus(
                child: IgnorePointer(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 52 * (tokens.density.typeScale - 1) / 2,
                    ),
                    child: Transform.scale(
                      scale: tokens.density.typeScale,
                      child: Switch(value: value, onChanged: told),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return _Surface(
      SwitchListTile(
        autofocus: autofocus,
        secondary: _leading(icon),
        title: words,
        value: value,
        onChanged: told,
        minTileHeight: tokens.density.rowHeight,
      ),
    );
  }
}

class ShioriValueRow<T> extends StatelessWidget {
  const ShioriValueRow({
    super.key,
    required this.title,
    this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
    this.description,
    this.autofocus = false,
    this.searchHint,
    this.noMatchesLabel,
    this.unknownLabel,
  });

  final String title;
  final IconData? icon;
  final T value;
  final List<ShioriChoice<T>> options;

  final ValueChanged<T>? onChanged;

  final String? description;
  final bool autofocus;

  final String? searchHint;

  final String? noMatchesLabel;

  final String? unknownLabel;

  @override
  Widget build(BuildContext context) {
    final current = options.where((o) => o.value == value).firstOrNull;
    final label = current?.label ?? unknownLabel ?? '$value';
    return ShioriSettingRow(
      autofocus: autofocus,
      title: title,
      icon: icon,
      enabled: onChanged != null,
      subtitle: description,
      value: label,
      onTap: onChanged == null
          ? null
          : () async {
              // Wrapped in a record because null can be one of the values
              final picked = await showShioriChoice<(T,)>(
                context,
                title: title,
                options: [
                  for (final option in options)
                    ShioriChoice(
                      (option.value,),
                      option.label,
                      subtitle: option.subtitle,
                      icon: option.icon,
                      leading: option.leading,
                    ),
                ],
                selected: (value,),
                searchHint: searchHint,
                noMatchesLabel: noMatchesLabel,
              );
              if (picked case (final choice,) when choice != value) {
                onChanged!(choice);
              }
            },
    );
  }
}

class _Surface extends StatelessWidget {
  const _Surface(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Material(type: MaterialType.transparency, child: child);
}

Widget _words(
  ShioriTokens tokens, {
  required Text title,
  String value = '',
  String? note,
  required bool enabled,
}) {
  final muted = enabled
      ? tokens.color.fgMuted
      : tokens.color.fg.withValues(alpha: Alphas.disabled);
  return RowWords(
    title: title,
    value: value.isEmpty
        ? null
        : Text(value, style: tokens.text.row.copyWith(color: muted)),
    note: note == null || note.isEmpty
        ? null
        : Text(note, style: tokens.text.meta.copyWith(color: muted)),
  );
}

Widget? _leading(IconData? icon, [Color? color]) =>
    icon == null ? null : _LeadingIcon(icon, color);

class _LeadingIcon extends StatelessWidget {
  const _LeadingIcon(this.icon, this.color);

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      Icon(icon, color: color, size: context.shiori.scaled(24));
}
