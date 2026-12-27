import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/player/widgets/picture_panel.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ShowPicker<T> extends StatelessWidget {
  const ShowPicker({
    super.key,
    required this.site,
    required this.name,
    required this.focus,
    required this.shows,
    required this.rowOf,
    required this.onSearch,
    required this.onRetry,
    required this.onBack,
    this.onSearchAgain,
  });

  final String site;
  final TextEditingController name;
  final FocusNode focus;
  final AsyncValue<List<T>> shows;
  final ShowRow Function(T show) rowOf;
  final ValueChanged<String> onSearch;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  final VoidCallback? onSearchAgain;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PicturePanel(
      title: site,
      note: l10n.choose_show,
      onBack: onBack,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SiteSearch(name: name, focus: focus, onSearch: onSearch),
          Flexible(
            child: SiteList(
              site: site,
              list: shows,
              onRetry: onRetry,
              builder: (shows) => ListView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: shows.length,
                itemBuilder: (_, i) => rowOf(shows[i]),
              ),
            ),
          ),
          if (onSearchAgain case final again?)
            ShioriListRow(
              leading: const Icon(Symbols.restart_alt_rounded),
              title: l10n.search_automatically_again,
              onTap: again,
            ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ShioriSpace.s16,
              ShioriSpace.s12,
              ShioriSpace.s16,
              ShioriSpace.s12,
            ),
            child: Text(l10n.choice_stays, style: context.shiori.caption),
          ),
        ],
      ),
    );
  }
}

class SiteSearch extends StatelessWidget {
  const SiteSearch({
    super.key,
    required this.name,
    required this.focus,
    required this.onSearch,
    this.beside,
  });

  final TextEditingController name;
  final FocusNode focus;
  final ValueChanged<String> onSearch;
  final Widget? beside;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      ShioriSpace.s16,
      ShioriSpace.s4,
      ShioriSpace.s16,
      ShioriSpace.s8,
    ),
    child: Row(
      spacing: ShioriSpace.s8,
      children: [
        Expanded(
          child: ShioriSearchField(
            controller: name,
            focusNode: focus,
            hint: context.l10n.search,
            onSubmitted: onSearch,
          ),
        ),
        ?beside,
      ],
    ),
  );
}

class SiteList<T> extends StatelessWidget {
  const SiteList({
    super.key,
    required this.site,
    required this.list,
    required this.onRetry,
    required this.builder,
  });

  final String site;
  final AsyncValue<List<T>> list;
  final VoidCallback onRetry;
  final Widget Function(List<T> list) builder;

  @override
  Widget build(BuildContext context) => switch (list) {
    AsyncData(value: final list) when list.isEmpty => ShioriEmptyState(
      mood: ShioriMood.searching,
      title: context.l10n.no_result,
      compact: true,
    ),
    AsyncData(value: final list) => builder(list),
    AsyncError(:final error) => ErrorState(
      who: site,
      detail: error,
      onRetry: onRetry,
      compact: true,
    ),
    _ => const ShioriLoading(),
  };
}

class ShowRow extends StatelessWidget {
  const ShowRow({
    super.key,
    required this.title,
    required this.cover,
    required this.onTap,
    this.about = '',
    this.chosen = false,
    this.busy = false,
    this.trailing,
  });

  final String title;
  final Widget Function(double height) cover;
  final VoidCallback onTap;

  final String about;
  final bool chosen;

  final bool busy;

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    return Semantics(
      selected: chosen,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ShioriSpace.s16,
            vertical: ShioriSpace.s8,
          ),
          child: Row(
            spacing: ShioriSpace.s12,
            children: [
              cover(tokens.scaled(56)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tokens.text.row.copyWith(
                        color: tokens.color.fg,
                        fontWeight: chosen ? FontWeight.w700 : null,
                      ),
                    ),
                    if (about.isNotEmpty) Text(about, style: tokens.caption),
                  ],
                ),
              ),
              if (busy)
                const ShioriLoading.inline()
              else if (trailing case final trailing?)
                trailing
              else if (chosen)
                Icon(Symbols.check_rounded, color: tokens.color.accentInk)
              else
                Icon(
                  Symbols.chevron_right_rounded,
                  color: tokens.color.fgMuted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
