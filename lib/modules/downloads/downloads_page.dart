import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/downloads_part.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/downloads/providers/queued_titles.dart';
import 'package:mangayomi/modules/downloads/widgets/download_queue_list.dart';
import 'package:mangayomi/modules/downloads/widgets/downloaded_titles_list.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/modules/more/data_and_storage/downloads_by_title_screen.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:mangayomi/services/downloads_by_title.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class DownloadsPage extends ConsumerStatefulWidget {
  const DownloadsPage({super.key, this.part});

  final DownloadsPart? part;

  @override
  ConsumerState<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends ConsumerState<DownloadsPage> {
  late DownloadsPart _part =
      widget.part ??
      (downloadRepository.hasPending || !downloadRepository.hasDownloaded
          ? DownloadsPart.queue
          : DownloadsPart.kept);

  ItemType? _kind;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final queue = ref.watch(queuedTitlesProvider);
    final (:titles, :found) = ref.watch(downloadsByTitleProvider);
    final read = queue != null && titles != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.downloads),
        leading: isTv
            ? IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                autofocus: true,
                icon: const BackButtonIcon(),
                onPressed: () => Navigator.of(context).pop(),
              )
            : null,
        actions: [
          if (read && queue.isNotEmpty && _part == DownloadsPart.queue)
            _menu(context, queue),
        ],
      ),
      body: !read
          ? ShioriLoadingRegion(
              label: l10n.loading,
              child: ListView(
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var i = 0; i < 6; i++) const ShioriSkeletonRow(),
                ],
              ),
            )
          : queue.isEmpty && titles.isEmpty
          ? ShioriEmptyState(
              mood: ShioriMood.asleep,
              title: l10n.no_downloads,
              message: l10n.no_downloads_hint,
              actionLabel: l10n.library,
              onAction: () =>
                  context.go(libraryRouteFor(ref.read(currentKindProvider))),
            )
          : _lists(context, queue, titles, found),
    );
  }

  Widget _lists(
    BuildContext context,
    List<QueuedTitle> queue,
    List<DownloadedTitle> titles,
    Map<int, List<FoundFile>> found,
  ) {
    final l10n = context.l10n;
    final showsQueue = _part == DownloadsPart.queue;
    final counts = <ItemType, int>{};
    void count(Manga manga, int many) =>
        counts[manga.itemType] = (counts[manga.itemType] ?? 0) + many;
    if (showsQueue) {
      for (final title in queue) {
        count(title.manga, title.downloads.length);
      }
    } else {
      for (final title in titles) {
        count(title.manga, 1);
      }
    }
    final kind = counts.containsKey(_kind) ? _kind : null;
    bool shown(Manga manga) => kind == null || manga.itemType == kind;
    final queued = [
      for (final title in queue)
        if (shown(title.manga)) title,
    ];
    final onDevice = [
      for (final title in titles)
        if (shown(title.manga)) title,
    ];
    final left = queue.fold(
      0,
      (n, title) =>
          n + title.downloads.where((d) => !hasFailed(d.record)).length,
    );
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              ShioriSpace.s16,
              ShioriSpace.s8,
              ShioriSpace.s16,
              ShioriSpace.s4,
            ),
            child: ShioriSegmentedControl(
              segments: [
                ShioriSegment(
                  value: DownloadsPart.queue,
                  label: [l10n.queue, if (left > 0) left].join(' · '),
                ),
                ShioriSegment(
                  value: DownloadsPart.kept,
                  label: [
                    l10n.sources_on_device(deviceWord(context)),
                    if (titles.isNotEmpty)
                      downloadedSize([
                        for (final title in titles) ...title.chapters,
                      ], found),
                  ].join(' · '),
                ),
              ],
              selected: _part,
              onSelected: (part) => setState(() => _part = part),
            ),
          ),
        ),
        if (counts.length > 1)
          SliverToBoxAdapter(
            child: ShioriChips.line(
              children: [
                for (final (of, label) in [
                  (null, l10n.all),
                  for (final of in ItemType.values)
                    if (counts[of] case final count?)
                      (of, '${of.localizedMany(l10n)} · $count'),
                ])
                  FilterChip(
                    label: Text(label),
                    selected: kind == of,
                    onSelected: (_) => setState(() => _kind = of),
                  ),
              ],
            ),
          ),
        if (showsQueue)
          DownloadQueueList(shown: queued, all: queue)
        else
          DownloadedTitlesList(titles: onDevice, found: found),
        SliverPadding(padding: pageBottomInsets(context)),
      ],
    );
  }

  Widget _menu(BuildContext context, List<QueuedTitle> queue) {
    final l10n = context.l10n;
    final all = [for (final title in queue) ...title.downloads];
    final failed = [...all.where((download) => hasFailed(download.record))];
    return ShioriMenuButton(
      tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
      items: [
        if (DownloadQueueOrder.order.isNotEmpty)
          ShioriMenuItem(
            label: l10n.queue_in_chapter_order,
            icon: Symbols.format_list_numbered_rounded,
            onSelected: () => DownloadQueueOrder.setOrder([
              for (final title in queue) ...inChapterOrder(title),
            ]),
          ),
        if (failed.isNotEmpty)
          ShioriMenuItem(
            label: l10n.clear_failed_downloads,
            icon: Symbols.clear_all_rounded,
            onSelected: () => _cancel(
              failed,
              title: l10n.clear_failed_downloads,
              message: l10n.clear_failed_downloads_msg,
            ),
          ),
        ShioriMenuItem(
          label: l10n.cancel_all_downloads,
          icon: Symbols.cancel_rounded,
          destructive: true,
          onSelected: () => _cancel(
            all,
            title: l10n.cancel_all_downloads,
            message: l10n.cancel_all_downloads_msg,
            destructive: true,
          ),
        ),
      ],
    );
  }

  Future<void> _cancel(
    List<QueuedChapter> downloads, {
    required String title,
    required String message,
    bool destructive = false,
  }) async {
    final confirmed = await showShioriConfirm(
      context,
      title: title,
      message: message,
      confirmLabel: title,
      cancelLabel: context.l10n.cancel,
      destructive: destructive,
    );
    if (!confirmed) return;
    await cancelDownloads([for (final d in downloads) d.chapter]);
  }
}
