import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/modules/settings/settings_index.dart';
import 'package:mangayomi/modules/settings/settings_pages.dart';
import 'package:mangayomi/modules/widgets/desktop_keys.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/router/router.dart' show createRoute;
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

String foldForSearch(String text) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyyoa';
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final ch in lower.split('')) {
    if (ch == '-') continue;
    final i = from.indexOf(ch);
    out.write(i < 0 ? ch : to[i]);
  }
  return out.toString();
}

List<SettingsEntry> searchSettings(
  String query,
  AppLocalizations l10n, {
  List<SettingsEntry>? entries,
}) {
  final words = foldForSearch(query)
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return const [];
  final named = <SettingsEntry>[];
  final placed = <SettingsEntry>[];
  final seen = <String, SettingsEntry>{};
  for (final entry in entries ?? settingsEntries()) {
    final name = foldForSearch('${entry.title(l10n)} ${entry.words}');
    final path = foldForSearch(
      [
        name,
        entry.page.title(l10n),
        ?entry.tab?.title(l10n),
        ?entry.group?.call(l10n),
      ].join(' '),
    );
    if (!words.every(path.contains)) continue;
    final key = '${entry.page.name} ${entry.tab?.name} ${entry.title(l10n)}';
    final same = seen[key];
    if (same != null) {
      if (!same.isGroup || entry.isGroup) continue;
      named.remove(same);
      placed.remove(same);
    }
    seen[key] = entry;
    (words.every(name.contains) ? named : placed).add(entry);
  }
  return [...named, ...placed];
}

void openSettingsEntry(
  BuildContext context,
  WidgetRef ref,
  SettingsEntry entry, {
  bool replace = false,
}) {
  final l10n = context.l10n;
  final router = GoRouter.of(context);
  final unmet = entry.needs.where((n) => !n.met(ref, context)).firstOrNull;
  final route = entry.route ?? entry.page.route;
  final target = unmet != null
      ? SettingsTarget(tab: unmet.tab ?? entry.tab, row: unmet.row(l10n))
      : SettingsTarget(
          tab: entry.tab,
          row: entry.whole || entry.isGroup
              ? null
              : entry.opener?.call(l10n) ?? entry.title(l10n),
          group: entry.group?.call(l10n),
        );
  unawaited(
    replace
        ? router.pushReplacement(route, extra: target)
        : router.push(route, extra: target),
  );
}

List<(String, List<SettingsPage>)> settingsGroups(
  WidgetRef ref,
  AppLocalizations l10n,
) {
  final animeOnly = ref.watch(animeOnlyTvModeProvider);
  final hidden = ref.watch(hideItemsStateProvider);
  return [
    (l10n.group_app, [SettingsPage.appearance, SettingsPage.library]),
    (
      l10n.group_reading_watching,
      [
        if (!animeOnly && !hidden.contains('/MangaLibrary'))
          SettingsPage.mangaReader,
        if (!animeOnly && !hidden.contains('/NovelLibrary'))
          SettingsPage.novelReader,
        if (!hidden.contains('/AnimeLibrary')) SettingsPage.player,
        SettingsPage.learning,
        if (isDesktop) SettingsPage.keyboard,
      ],
    ),
    (
      l10n.group_files_sources,
      [
        SettingsPage.downloads,
        SettingsPage.backup,
        SettingsPage.sources,
        SettingsPage.tracking,
      ],
    ),
    (l10n.other, [if (!isLinux) SettingsPage.security, SettingsPage.about]),
  ];
}

class SettingsSearchButton extends StatelessWidget {
  const SettingsSearchButton(this.page, {super.key});

  final SettingsPage page;

  @override
  Widget build(BuildContext context) {
    void open() =>
        Navigator.of(context)
            .push(createRoute<void>(page: _SettingsSearchPage(page)));
    return PageKeys(
      find: open,
      child: IconButton(
        tooltip: context.l10n.search_settings,
        icon: const Icon(Symbols.search_rounded),
        onPressed: open,
      ),
    );
  }
}

class _SettingsSearchPage extends ConsumerStatefulWidget {
  const _SettingsSearchPage(this.page);

  final SettingsPage page;

  @override
  ConsumerState<_SettingsSearchPage> createState() =>
      _SettingsSearchPageState();
}

class _SettingsSearchPageState extends ConsumerState<_SettingsSearchPage> {
  var _query = '';

  void _open(SettingsEntry entry) {
    Navigator.of(context).pop();
    openSettingsEntry(
      context,
      ref,
      entry,
      replace: entry.route == null && entry.page == widget.page,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final listed = {
      for (final (_, pages) in settingsGroups(ref, l10n)) ...pages,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.search_settings)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ShioriSpace.s16,
              vertical: ShioriSpace.s8,
            ),
            child: ShioriSearchField(
              hint: l10n.search_settings,
              autofocus: true,
              onChanged: (query) => setState(() => _query = query),
            ),
          ),
          Expanded(
            child: SettingsSearchResults(
              query: _query,
              pages: listed,
              first: widget.page,
              onOpen: _open,
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsSearchResults extends ConsumerWidget {
  const SettingsSearchResults({
    super.key,
    required this.query,
    required this.pages,
    this.first,
    this.onOpen,
  });

  final String query;
  final Set<SettingsPage> pages;

  final SettingsPage? first;
  final ValueChanged<SettingsEntry>? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final all = query.trim().isEmpty
        ? settingsEntries().where((e) => e.page == first && !e.whole)
        : searchSettings(query, l10n);
    final found = [
      for (final entry in all)
        if (pages.contains(entry.page) && (entry.visible?.call(ref) ?? true))
          entry,
    ];
    final hits = [
      ...found.where((e) => e.page == first),
      ...found.where((e) => e.page != first),
    ];
    if (hits.isEmpty) {
      return ShioriEmptyState(
        mood: ShioriMood.searching,
        title: l10n.settings_search_none(query),
        compact: true,
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: hits.length,
      itemBuilder: (context, i) => _Result(
        hits[i],
        onTap: () => onOpen == null
            ? openSettingsEntry(context, ref, hits[i])
            : onOpen!(hits[i]),
      ),
    );
  }
}

class _Result extends ConsumerWidget {
  const _Result(this.entry, {required this.onTap});

  final SettingsEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final unmet = entry.needs.where((n) => !n.met(ref, context)).firstOrNull;
    final title = entry.title(l10n);
    final page = entry.page.title(l10n);
    final tab = entry.tab?.title(l10n);
    final group = entry.isGroup ? null : entry.group?.call(l10n);
    final path = [
      page,
      ?(tab == page ? null : tab),
      ?(group == tab ? null : group),
    ].join(' › ');
    return ListTile(
      leading: Icon(entry.page.icon),
      title: Text(title),
      subtitle: Text(unmet == null ? path : '$path\n${unmet.note(l10n)}'),
      onTap: onTap,
    );
  }
}
