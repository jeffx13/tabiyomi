import 'dart:async';

import 'package:collection/collection.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/modules/downloads/missing_extras.dart';
import 'package:mangayomi/modules/downloads/widgets/download_actions.dart';
import 'package:mangayomi/modules/downloads/widgets/queue_rows.dart';
import 'package:mangayomi/modules/more/data_and_storage/downloads_by_title_screen.dart';
import 'package:mangayomi/modules/widgets/swipe_to_delete.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/downloads_by_title.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/utils/pinyin.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class DownloadedTitlesList extends StatefulWidget {
  const DownloadedTitlesList({
    super.key,
    required this.titles,
    required this.found,
  });

  final List<DownloadedTitle> titles;
  final Map<int, List<FoundFile>> found;

  @override
  State<DownloadedTitlesList> createState() => _DownloadedTitlesListState();
}

class _DownloadedTitlesListState extends State<DownloadedTitlesList> {
  bool get _byName => settingsRepository.current.downloadedByName ?? false;

  Future<void> _sort({required bool byName}) async {
    await settingsRepository.update((s) => s.downloadedByName = byName);
    if (mounted) setState(() {});
  }

  List<DownloadedTitle> _sorted() {
    final byName = widget.titles.sorted(
      (a, b) => compareNatural(
        nameToSortBy(a.manga.name ?? ''),
        nameToSortBy(b.manga.name ?? ''),
      ),
    );
    if (_byName) return byName;
    final sizes = {
      for (final title in byName)
        title: downloadedBytes(title.chapters, widget.found),
    };
    if (sizes.containsValue(null)) return byName;
    mergeSort(byName, compare: (a, b) => sizes[b]!.compareTo(sizes[a]!));
    return byName;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    if (widget.titles.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: ShioriEmptyState(
          mood: ShioriMood.asleep,
          title: l10n.no_downloads,
          message: l10n.no_downloads_hint,
        ),
      );
    }
    final titles = _sorted();
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: ShioriSectionHeader(
            overline: true,
            title: l10n.local_folder_titles(titles.length),
            trailing: ShioriMenuButton(
              tooltip: l10n.sort,
              icon: Symbols.sort_rounded,
              items: [
                ShioriMenuItem(
                  label: l10n.sort_largest_first,
                  checked: !_byName,
                  onSelected: () => _sort(byName: false),
                ),
                ShioriMenuItem(
                  label: l10n.by_name,
                  checked: _byName,
                  onSelected: () => _sort(byName: true),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: DeleteReadDownloads(
            chapters: [for (final title in titles) ...title.chapters],
            found: widget.found,
            iconWidth: DownloadsCover.width,
          ),
        ),
        SliverList.builder(
          itemCount: titles.length,
          itemBuilder: (context, index) {
            final (:manga, :chapters) = titles[index];
            final missing = missingExtras(l10n, chapters);
            void delete() => deleteDownloadsAndMeasure(context, chapters);
            void menu() => _menu(context, titles[index], delete);
            return SwipeToDelete(
              key: ValueKey(manga.id),
              onDelete: delete,
              child: ShioriListRow(
                leading: DownloadsCover(manga),
                title: manga.name ?? '',
                titleMaxLines: 2,
                subtitle: countOfChapters(
                  l10n,
                  manga.itemType,
                  chapters.length,
                ),
                detail: missing,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      downloadedSize(chapters, widget.found),
                      style: tokens.text.row.copyWith(
                        color: tokens.color.fgMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (missing != null) FetchMissingButton(chapters),
                  ],
                ),
                onTap: () => Navigator.of(context)
                    .push(createRoute(page: DownloadedTitleScreen(manga.id!))),
                onLongPress: menu,
                onSecondaryTap: menu,
              ),
            );
          },
        ),
      ],
    );
  }

  void _menu(BuildContext context, DownloadedTitle title, VoidCallback delete) {
    final l10n = context.l10n;
    showActions(context, title.manga.name ?? '', [
      ShioriMenuItem(
        label: l10n.open_title,
        icon: Symbols.open_in_new_rounded,
        onSelected: () =>
            context.push('/manga-reader/detail', extra: title.manga.id),
      ),
      ShioriMenuItem(
        label: l10n.delete_downloads_of_title,
        icon: Symbols.delete_rounded,
        destructive: true,
        onSelected: delete,
      ),
    ]);
  }
}
