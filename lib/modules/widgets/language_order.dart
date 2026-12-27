import 'package:mangayomi/modules/widgets/row_handle.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

typedef NamedLanguage = ({String code, String name});

class LanguageOrder extends StatefulWidget {
  const LanguageOrder({
    super.key,
    required this.help,
    required this.chosen,
    required this.others,
    required this.onChanged,
    this.keepsOne = false,
  });

  final String help;
  final List<NamedLanguage> chosen, others;
  final ValueChanged<List<String>> onChanged;

  final bool keepsOne;

  @override
  State<LanguageOrder> createState() => _LanguageOrderState();
}

class _LanguageOrderState extends State<LanguageOrder> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<String> get _codes => [
    for (final (:code, name: _) in widget.chosen) code,
  ];

  void _move(int from, int to) {
    final codes = _codes;
    codes.insert(to, codes.removeAt(from));
    widget.onChanged(codes);
  }

  bool _isTyped(NamedLanguage language) {
    final typed = _search.text.trim().toLowerCase();
    return [
      language.name,
      completeLanguageNameEnglish(language.code),
      completeLanguageNameEnglish(language.code.split('-').first),
    ].any((name) => name.toLowerCase().contains(typed));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final chosen = widget.chosen;
    final others = widget.others.where(_isTyped).toList();
    return CustomScrollView(
      shrinkWrap: true,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
          sliver: SliverToBoxAdapter(
            child: Text(widget.help, style: context.shiori.caption),
          ),
        ),
        SliverReorderableList(
          itemCount: chosen.length,
          onReorderItem: _move,
          itemBuilder: (context, i) => Material(
            key: ValueKey(chosen[i].code),
            type: MaterialType.transparency,
            child: Row(
              children: [
                if (!isTv) RowHandle(i),
                Expanded(child: ListTile(title: Text(chosen[i].name))),
                if (isTv && i > 0)
                  IconButton(
                    tooltip: WidgetsLocalizations.of(context).reorderItemUp,
                    icon: const Icon(Symbols.keyboard_arrow_up_rounded),
                    onPressed: () => _move(i, i - 1),
                  ),
                if (chosen.length > 1 || !widget.keepsOne)
                  IconButton(
                    tooltip: l10n.remove,
                    icon: const Icon(Symbols.close_rounded),
                    onPressed: () => widget.onChanged(_codes..removeAt(i)),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.all(ShioriSpace.s16),
          sliver: SliverToBoxAdapter(
            child: ShioriSearchField(
              hint: l10n.search,
              controller: _search,
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        SliverList.builder(
          itemCount: others.length,
          itemBuilder: (context, i) => ListTile(
            key: ValueKey(others[i].code),
            autofocus: isTv && chosen.isEmpty && i == 0,
            leading: const Icon(Symbols.add_rounded),
            title: Text(others[i].name),
            onTap: () => widget.onChanged([..._codes, others[i].code]),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + ShioriSpace.s8,
          ),
        ),
      ],
    );
  }
}
