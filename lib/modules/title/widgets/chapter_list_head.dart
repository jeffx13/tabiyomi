import 'package:flutter/foundation.dart';
import 'package:mangayomi/modules/downloads/widgets/title_downloads_line.dart';
import 'package:mangayomi/modules/title/widgets/catch_up_line.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/title/widgets/chapter_count_header.dart';
import 'package:mangayomi/modules/title/widgets/chapter_quick_filters.dart';
import 'package:mangayomi/modules/title/widgets/unlisted_chapters.dart';
import 'package:mangayomi/modules/widgets/bottom_select_bar.dart';
import 'package:mangayomi/modules/widgets/chapter_range_chips.dart';
import 'package:mangayomi/providers/downloaded_only_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:shiori/shiori.dart';

class ChapterListTools extends StatelessWidget {
  const ChapterListTools({
    super.key,
    required this.manga,
    required this.chapters,
    required this.isLocalArchive,
    required this.ranges,
    required this.shownRow,
    required this.current,
    required this.onRange,
    required this.onCurrent,
    required this.onSort,
    required this.onNumber,
    this.under = const [],
  });

  final Manga manga;

  final List<Chapter> chapters;
  final bool isLocalArchive;
  final List<ChapterRange> ranges;

  final ValueListenable<int> shownRow;

  final Chapter? current;
  final ValueChanged<int> onRange;

  final ValueChanged<Chapter> onCurrent;
  final VoidCallback onSort;
  final VoidCallback onNumber;

  final List<Widget> under;

  @override
  Widget build(BuildContext context) {
    final none = manga.chapters.isEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!none || isLocalArchive)
          ChapterCountHeader(
            manga: manga,
            listed: withoutTrailers(chapters).length,
            isLocalArchive: isLocalArchive,
            current: current,
            onCurrent: () => onCurrent(current!),
            onSort: none ? null : onSort,
            onNumber: none ? null : onNumber,
          ),
        ...under,
        if (!none)
          Consumer(
            builder: (context, ref, child) => OffWhileSelecting(
              selecting: ref.watch(isLongPressedStateProvider),
              child: child!,
            ),
            child: ChapterQuickFilters(manga: manga),
          ),
        if (ranges.isNotEmpty)
          ValueListenableBuilder(
            valueListenable: shownRow,
            builder: (context, row, _) => ChapterRangeChips(
              ranges: ranges,
              marked: ranges.lastWhere((range) => range.start <= row).start,
              onSelected: onRange,
            ),
          ),
      ],
    );
  }
}

class ChapterListHead extends ConsumerWidget {
  const ChapterListHead({
    super.key,
    required this.manga,
    required this.chapters,
    required this.isLocalArchive,
    required this.sourceExist,
    required this.tools,
    required this.onRefresh,
    this.instead,
  });

  final Manga manga;

  final List<Chapter> chapters;
  final bool isLocalArchive;
  final bool sourceExist;

  final Widget Function(List<Widget> under) tools;

  final VoidCallback onRefresh;

  final Widget? instead;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (instead case final instead?) return instead;
    final none = manga.chapters.isEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tools([
          if (sourceExist) UnlistedChaptersLine(manga: manga),
          if (!none && manga.id != null) CatchUpLine(manga: manga),
        ]),
        TitleDownloadsLine(manga: manga),
        if (chapters.isEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: none ? 0 : context.height(1),
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: _empty(context, ref),
            ),
          ),
      ],
    );
  }

  Widget _empty(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final filtering =
        manga.chapters.isNotEmpty &&
        (ref.watch(downloadedOnlyStateProvider) ||
            !ref.watch(chapterFilterResultStateProvider(manga: manga)));
    final gone = !filtering && !isLocalArchive && !sourceExist;
    final searched = gone && !(manga.favorite ?? false);
    return Padding(
      padding: const EdgeInsets.only(top: ShioriSpace.s24),
      child: ShioriEmptyState(
        compact: true,
        mood: filtering ? ShioriMood.searching : ShioriMood.smiling,
        title: filtering
            ? l10n.no_chapters_match_filters
            : gone
            ? l10n.source_not_installed_named(manga.source ?? '')
            : manga.itemType == ItemType.anime
            ? l10n.no_episodes
            : l10n.no_chapters,
        message: filtering || isLocalArchive || !sourceExist
            ? null
            : l10n.pull_to_refresh_chapters,
        actionLabel: filtering
            ? l10n.clear_filters
            : searched
            ? l10n.creator_search_all
            : sourceExist && !isLocalArchive
            ? l10n.refresh
            : null,
        onAction: filtering
            ? () => clearChapterFilters(ref, manga)
            : searched
            ? () => context.push(
                '/globalSearch',
                extra: (withoutDub(manga.name ?? ''), manga.itemType),
              )
            : sourceExist && !isLocalArchive
            ? onRefresh
            : null,
      ),
    );
  }
}

void clearChapterFilters(WidgetRef ref, Manga manga) {
  final id = manga.id!;
  if (ref.read(downloadedOnlyStateProvider) &&
      !(manga.isLocalArchive ?? false)) {
    ref.read(downloadedOnlyStateProvider.notifier).setDownloadedOnly(false);
  }
  ref.read(chapterFilterUnreadStateProvider(mangaId: id).notifier).setType(0);
  ref
      .read(chapterFilterBookmarkedStateProvider(mangaId: id).notifier)
      .setType(0);
  ref
      .read(chapterFilterDownloadedStateProvider(mangaId: id).notifier)
      .setType(0);
  ref.read(scanlatorsFilterStateProvider(mangaId: id).notifier).set([]);
}
