import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/library/widgets/active_filter_chips.dart';
import 'package:mangayomi/modules/library/widgets/continue_shelf.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/library/providers/library_state_provider.dart';
import 'package:mangayomi/modules/library/providers/tri_state_filter.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/modules/library/providers/library_source_badge_provider.dart';
import 'package:mangayomi/modules/title/widgets/chapter_filter_list_tile_widget.dart';
import 'package:mangayomi/modules/title/widgets/chapter_sort_list_tile_widget.dart';
import 'package:mangayomi/modules/widgets/tabbed_sheet.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/platform_utils.dart';

void showLibrarySettingsSheet({
  required BuildContext context,
  required ItemType itemType,
  required List<Manga> entries,
}) {
  final l10n = l10nLocalizations(context)!;
  showTabbedSheet(
    context,
    of: SheetOf.library,
    tabs: [
      Tab(text: l10n.filter),
      Tab(text: l10n.sort),
      Tab(text: l10n.display),
    ],
    children: [
      _FilterTab(itemType: itemType, entries: entries),
      _SortTab(itemType: itemType),
      _DisplayTab(itemType: itemType),
    ],
  );
}

class _FilterTab extends ConsumerWidget {
  final ItemType itemType;
  final List<Manga> entries;

  const _FilterTab({required this.itemType, required this.entries});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context)!;
    final available = librarySources(entries);
    final picked = ref
        .watch(libraryPickedSourcesStateProvider(itemType: itemType))
        .where(available.contains)
        .toList();
    return Column(
      children: [
        for (final filter in LibraryFilter.of(itemType))
          ListTileChapterFilter(
            label: switch (filter) {
              LibraryFilter.downloaded => l10n.downloaded,
              LibraryFilter.unread =>
                itemType != ItemType.anime ? l10n.unread : l10n.unwatched,
              LibraryFilter.started => l10n.started,
              LibraryFilter.bookmarked => l10n.bookmarked,
              LibraryFilter.completed => l10n.series_ended,
              LibraryFilter.tracking => l10n.tracked,
              LibraryFilter.finished => l10n.book_is_finished,
            },
            type: ref.watch(
              libraryFilterStateProvider(itemType: itemType, filter: filter),
            ),
            onTap: () => ref
                .read(
                  libraryFilterStateProvider(
                    itemType: itemType,
                    filter: filter,
                  ).notifier,
                )
                .cycle(),
          ),
        if (available.length > 1 || picked.isNotEmpty)
          ShioriListRow(
            leading: const Icon(Symbols.filter_list_rounded),
            title: l10n.sources,
            subtitle: picked.isEmpty ? null : picked.join(', '),
            onTap: () async {
              final chosen = await showShioriMultiChoice<String>(
                context,
                title: l10n.sources,
                confirmLabel: l10n.filter,
                selected: picked.toSet(),
                options: [for (final s in available) ShioriChoice(s, s)],
              );
              if (chosen == null) return;
              ref
                  .read(
                    libraryPickedSourcesStateProvider(itemType: itemType)
                        .notifier,
                  )
                  .set(chosen.toList());
            },
          ),
      ],
    );
  }
}

class _SortTab extends ConsumerWidget {
  final ItemType itemType;

  const _SortTab({required this.itemType});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = sortLibraryMangaStateProvider(itemType: itemType);
    final sort = ref.watch(provider);
    return Column(
      children: [
        for (var i = 0; i < 7; i++)
          ListTileChapterSort(
            label: _getSortNameByIndex(i, context, itemType),
            // The row's reverse means ascending, the library's means descending
            reverse: !(sort.reverse ?? false),
            onTap: () => ref.read(provider.notifier).set(i),
            showLeading: sort.index == i,
          ),
      ],
    );
  }
}

String _getSortNameByIndex(int index, BuildContext context, ItemType itemType) {
  final l10n = l10nLocalizations(context)!;
  return switch (index) {
    0 => l10n.alphabetically,
    1 => itemType != ItemType.anime ? l10n.last_read : l10n.last_watched,
    2 => l10n.last_update_check,
    3 => itemType != ItemType.anime ? l10n.unread_count : l10n.unwatched_count,
    4 => itemType != ItemType.anime ? l10n.total_chapters : l10n.total_episodes,
    5 => itemType != ItemType.anime ? l10n.latest_chapter : l10n.latest_episode,
    _ => l10n.date_added,
  };
}

typedef _Choice = (String, bool, void Function(bool));

class _DisplayTab extends ConsumerWidget {
  final ItemType itemType;

  const _DisplayTab({required this.itemType});

  Widget _switch(_Choice choice) =>
      ShioriSwitchRow(title: choice.$1, value: choice.$2, onChanged: choice.$3);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context)!;
    final display = ref.watch(
      libraryDisplayTypeStateProvider(itemType: itemType),
    );
    final displayV = ref.read(
      libraryDisplayTypeStateProvider(itemType: itemType).notifier,
    );
    _Choice of(String label, LibrarySwitch which) {
      final provider = librarySwitchStateProvider(
        itemType: itemType,
        which: which,
      );
      return (label, ref.watch(provider), ref.read(provider.notifier).set);
    }

    final badges = [
      of(
        itemType != ItemType.anime
            ? l10n.downloaded_chapters
            : l10n.downloaded_episodes,
        LibrarySwitch.downloadedBadge,
      ),
      of(l10n.language, LibrarySwitch.languageBadge),
      if (display != DisplayType.list)
        (
          l10n.source,
          ref.watch(librarySourceBadgeProvider),
          ref.read(librarySourceBadgeProvider.notifier).set,
        ),
      of(l10n.own_files, LibrarySwitch.ownFilesBadge),
    ];
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionLabel(l10n.display_mode),
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: ShioriSpace.s8,
              horizontal: ShioriSpace.s16,
            ),
            child: ShioriChips(
              children: [
                for (final e in DisplayType.values)
                  ChoiceChip(
                    label: Text(displayV.getLibraryDisplayTypeName(e, context)),
                    selected: e == display,
                    onSelected: (_) => displayV.setLibraryDisplayType(e),
                  ),
              ],
            ),
          ),

          if (display != DisplayType.list) _GridSizeSlider(itemType: itemType),

          _SectionLabel(l10n.badges),
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: ShioriSpace.s8,
              horizontal: ShioriSpace.s16,
            ),
            child: ShioriChips(
              children: [
                for (final (label, on, set) in badges)
                  FilterChip(label: Text(label), selected: on, onSelected: set),
              ],
            ),
          ),

          _SectionLabel(l10n.continue_reading),
          _switch((
            l10n.show_continue_shelf,
            ref.watch(continueShelfProvider),
            ref.read(continueShelfProvider.notifier).set,
          )),
          _switch(
            of(
              itemType != ItemType.anime
                  ? l10n.show_continue_reading_buttons
                  : l10n.show_continue_watching_buttons,
              LibrarySwitch.continueButton,
            ),
          ),

          _SectionLabel(l10n.tabs),
          _switch(of(l10n.show_category_tabs, LibrarySwitch.categoryTabs)),
          _switch(of(l10n.show_numbers_of_items, LibrarySwitch.numbersOfItems)),
          _switch((
            l10n.show_active_filters,
            ref.watch(activeFilterChipsProvider),
            ref.read(activeFilterChipsProvider.notifier).set,
          )),

          if (isTv && itemType == ItemType.anime) ...[
            _SectionLabel(context.l10n.tv_home_rows),
            _switch((
              l10n.genre_rows,
              ref.watch(tvHomeGenreRowsProvider),
              ref.read(tvHomeGenreRowsProvider.notifier).set,
            )),
          ],
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      ShioriSpace.s16,
      ShioriSpace.s16,
      ShioriSpace.s16,
      ShioriSpace.s4,
    ),
    child: ShioriGroupLabel(title),
  );
}

class _GridSizeSlider extends ConsumerWidget {
  final ItemType itemType;
  const _GridSizeSlider({required this.itemType});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gridSize =
        ref.watch(libraryGridSizeStateProvider(itemType: itemType)) ?? 0;
    final notifier = ref.read(
      libraryGridSizeStateProvider(itemType: itemType).notifier,
    );
    return ShioriSliderRow(
      title: context.l10n.grid_size,
      value: gridSize.toDouble(),
      min: 0,
      max: 7,
      divisions: 7,
      valueLabel: (v) => v == 0
          ? context.l10n.default0
          : context.l10n.n_per_row(v.round().toString()),
      onChanged: (v) => notifier.set(v.round()),
      onChangeEnd: (v) => notifier.set(v.round(), end: true),
    );
  }
}
