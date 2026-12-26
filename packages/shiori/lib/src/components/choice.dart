import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../tokens.dart';
import 'button.dart';
import 'search_field.dart';
import 'sheet.dart';

class ShioriChoice<T> {
  const ShioriChoice(
    this.value,
    this.label, {
    this.subtitle,
    this.icon,
    this.leading,
  });

  final T value;
  final String label;

  final String? subtitle;

  final IconData? icon;

  final Widget? leading;
}

Future<T?> showShioriChoice<T extends Object>(
  BuildContext context, {
  required String title,
  required List<ShioriChoice<T>> options,
  T? selected,
  String? searchHint,
  String? noMatchesLabel,
  String? message,
}) {
  return showShioriSheet<T>(
    context,
    title: title,
    scrollable: false,
    builder: (sheetContext) {
      void pick(T value) => Navigator.pop(sheetContext, value);
      final list = searchHint != null
          ? _SearchableChoice<T>(
              options: options,
              selected: selected,
              hint: searchHint,
              noMatchesLabel: noMatchesLabel,
              onPick: pick,
            )
          : _choiceList(options, selected, pick);
      if (message == null) return list;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Message(message),
          Flexible(child: list),
        ],
      );
    },
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        0,
        ShioriSpace.s16,
        ShioriSpace.s8,
      ),
      child: Text(
        text,
        style: tokens.text.meta.copyWith(color: tokens.color.fgMuted),
      ),
    );
  }
}

Widget _choiceList<T>(
  List<ShioriChoice<T>> options,
  T? selected,
  ValueChanged<T> onPick, {
  bool autofocus = true,
}) {
  final initial = options.indexWhere((o) => o.value == selected);
  final currentKey = GlobalKey();
  return _ChoiceList(
    currentKey: currentKey,
    key: ValueKey(options.length),
    itemCount: options.length,
    initialIndex: initial,
    itemBuilder: (_, i) {
      final option = options[i];
      final checked = i == initial;
      return ShioriChoiceRow(
        key: checked ? currentKey : null,
        title: option.label,
        subtitle: option.subtitle,
        leading:
            option.leading ?? (option.icon == null ? null : Icon(option.icon)),
        selected: checked,
        autofocus: autofocus && (checked || (initial < 0 && i == 0)),
        onTap: () => onPick(option.value),
      );
    },
  );
}

class _SearchableChoice<T> extends StatefulWidget {
  const _SearchableChoice({
    required this.options,
    required this.selected,
    required this.hint,
    required this.noMatchesLabel,
    required this.onPick,
  });

  final List<ShioriChoice<T>> options;
  final T? selected;
  final String hint;
  final String? noMatchesLabel;
  final ValueChanged<T> onPick;

  @override
  State<_SearchableChoice<T>> createState() => _SearchableChoiceState<T>();
}

class _SearchableChoiceState<T> extends State<_SearchableChoice<T>> {
  String _query = '';

  bool get _touch =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? widget.options
        : widget.options
              .where((o) => o.label.toLowerCase().contains(q))
              .toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ShioriSpace.s16,
            0,
            ShioriSpace.s16,
            ShioriSpace.s8,
          ),
          child: ShioriSearchField(
            autofocus: !_touch,
            hint: widget.hint,
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Flexible(
          child: shown.isEmpty && widget.noMatchesLabel != null
              ? _Message(widget.noMatchesLabel!)
              : _choiceList(
                  shown,
                  widget.selected,
                  widget.onPick,
                  autofocus: _touch,
                ),
        ),
      ],
    );
  }
}

Future<Set<T>?> showShioriMultiChoice<T>(
  BuildContext context, {
  required String title,
  required List<ShioriChoice<T>> options,
  Set<T> selected = const {},
  String? confirmLabel,
  String? message,
}) {
  return showShioriSheet<Set<T>>(
    context,
    title: title,
    scrollable: false,
    builder: (sheetContext) => _MultiChoice<T>(
      options: options,
      initial: selected,
      message: message,
      confirmLabel:
          confirmLabel ?? MaterialLocalizations.of(sheetContext).okButtonLabel,
    ),
  );
}

class _MultiChoice<T> extends StatefulWidget {
  const _MultiChoice({
    required this.options,
    required this.initial,
    required this.message,
    required this.confirmLabel,
  });

  final List<ShioriChoice<T>> options;
  final Set<T> initial;
  final String? message;
  final String confirmLabel;

  @override
  State<_MultiChoice<T>> createState() => _MultiChoiceState<T>();
}

class _MultiChoiceState<T> extends State<_MultiChoice<T>> {
  late final Set<T> _checked = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.message != null) _Message(widget.message!),
        Flexible(
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: _ChoiceList(
              itemCount: widget.options.length,
              initialIndex: -1,
              itemBuilder: (_, i) {
                final option = widget.options[i];
                return CheckboxListTile(
                  autofocus: i == 0,
                  value: _checked.contains(option.value),
                  secondary:
                      option.leading ??
                      (option.icon == null ? null : Icon(option.icon)),
                  title: Text(option.label),
                  subtitle: option.subtitle == null
                      ? null
                      : Text(option.subtitle!),
                  onChanged: (on) => setState(
                    () => on == true
                        ? _checked.add(option.value)
                        : _checked.remove(option.value),
                  ),
                );
              },
            ),
          ),
        ),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.all(ShioriSpace.s16),
          child: ShioriButton(
            label: widget.confirmLabel,
            expand: true,
            onPressed: () => Navigator.pop(context, _checked),
          ),
        ),
      ],
    );
  }
}

class _ChoiceList extends StatefulWidget {
  const _ChoiceList({
    super.key,
    this.currentKey,
    required this.itemCount,
    required this.initialIndex,
    required this.itemBuilder,
  });

  final GlobalKey? currentKey;
  final int itemCount;
  final int initialIndex;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<_ChoiceList> createState() => _ChoiceListState();
}

class _ChoiceListState extends State<_ChoiceList> {
  ScrollController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final row = context.shiori.density.rowHeight;
    _controller = ScrollController(
      initialScrollOffset: widget.initialIndex > 2
          ? (widget.initialIndex - 2) * row
          : 0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final current = widget.currentKey?.currentContext;
      if (mounted && current != null) {
        Scrollable.ensureVisible(current, alignment: 0.1);
      }
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: _controller,
      shrinkWrap: true,
      padding: EdgeInsets.only(
        bottom: ShioriSpace.s8 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: widget.itemCount,
      itemBuilder: widget.itemBuilder,
    );
  }
}

class ShioriChoiceRow extends StatelessWidget {
  const ShioriChoiceRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
    this.leading,
    this.action,
    this.below,
    this.autofocus = false,
  });

  final String title;
  final String? subtitle;

  final Widget? below;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading, action;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final check = selected
        ? Icon(Symbols.check_rounded, color: tokens.color.accentInk)
        : null;
    final name = Text(
      title,
      style: selected ? const TextStyle(fontWeight: FontWeight.w700) : null,
    );
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        autofocus: autofocus,
        selected: selected,
        leading: leading,
        title: below == null
            ? name
            : Row(
                children: [
                  Expanded(child: name),
                  ?check,
                  ?action,
                ],
              ),
        subtitle: below == null
            ? subtitle == null
                  ? null
                  : Text(subtitle!)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [if (subtitle != null) Text(subtitle!), below!],
              ),
        trailing: below != null
            ? null
            : action == null
            ? check
            : Row(mainAxisSize: MainAxisSize.min, children: [?check, action!]),
        minTileHeight: tokens.density.rowHeight,
        minVerticalPadding: subtitle == null && below == null
            ? null
            : ShioriSpace.s12,
        onTap: onTap,
      ),
    );
  }
}
