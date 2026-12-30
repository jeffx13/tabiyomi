import 'package:mangayomi/modules/title/widgets/catch_up_line.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/title/providers/isar_providers.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/title/widgets/chapter_count_header.dart';
import 'package:mangayomi/modules/title/widgets/chapter_quick_filters.dart';
import 'package:mangayomi/modules/title/widgets/read_action.dart';
import 'package:mangayomi/modules/title/widgets/unlisted_chapters.dart';
import 'package:mangayomi/modules/widgets/bottom_select_bar.dart';
import 'package:mangayomi/modules/widgets/chapter_range_chips.dart';
import 'package:mangayomi/providers/downloaded_only_state_provider.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/extensions/build_context_extensions.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:shiori/shiori.dart';

class ChapterListHead extends ConsumerWidget {
  const ChapterListHead({
    super.key,
    required this.manga,
    required this.chapters,
    required this.isLocalArchive,
    required this.sourceExist,
    required this.ranges,
    required this.onRange,
    required this.onJumpTo,
    required this.onSort,
    required this.onNumber,
    required this.onRefresh,
    this.instead,
  });

  final Manga manga;

  final List<Chapter> chapters;
  final bool isLocalArchive;
  final bool sourceExist;
  final List<ChapterRange> ranges;
  final ValueChanged<int> onRange;
  final ValueChanged<Chapter> onJumpTo;

  final VoidCallback onSort;
  final VoidCallback onNumber;

  final VoidCallback onRefresh;

  final Widget? instead;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (instead case final instead?) return instead;
    final none = manga.chapters.isEmpty;
    if (manga.id case final id?) ref.watch(historyChangesProvider(mangaId: id));
    final named = namedChapterOf(
      manga,
      manga.chapters.toList(),
      incognito: ref.watch(incognitoModeStateProvider),
    )?.chapter;
    final listed = chapters.any((c) => c.id == named?.id);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!none || isLocalArchive)
          ChapterCountHeader(
            manga: manga,
            chapterLength: withoutTrailers(chapters).length,
            isLocalArchive: isLocalArchive,
            current: named,
            onJumpToCurrent: named == null || !listed
                ? null
                : () => onJumpTo(named),
            onSort: none ? null : onSort,
            onNumber: chapters.isEmpty ? null : onNumber,
          ),
        if (sourceExist) UnlistedChaptersLine(manga: manga),
        if (!none && manga.id != null) CatchUpLine(manga: manga),
        if (!none)
          Consumer(
            builder: (context, ref, child) => OffWhileSelecting(
              selecting: ref.watch(isLongPressedStateProvider),
              child: child!,
            ),
            child: ChapterQuickFilters(manga: manga),
          ),
        if (ranges.isNotEmpty)
          ChapterRangeChips(ranges: ranges, onSelected: onRange),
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
