import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/providers/queue_next_downloads.dart';
import 'package:mangayomi/modules/downloads/providers/queued_titles.dart';
import 'package:mangayomi/modules/downloads/widgets/queue_rows.dart';
import 'package:mangayomi/modules/more/data_and_storage/downloads_by_title_screen.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/file_size.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

List<String> downloadChoiceLabels(
  AppLocalizations l10n, {
  bool anime = false,
}) => [
  anime ? l10n.next_episode : l10n.next_chapter,
  anime ? l10n.next_5_episodes : l10n.next_5_chapters,
  anime ? l10n.next_10_episodes : l10n.next_10_chapters,
  anime ? l10n.next_25_episodes : l10n.next_25_chapters,
  anime ? l10n.unwatched : l10n.unread,
  anime ? l10n.all_episodes : l10n.all_chapters,
];

const nextDownloadCounts = [1, 5, 10, 25];

List<ShioriMenuItem?> downloadMenuItems(
  AppLocalizations l10n, {
  required bool anime,
  required ValueChanged<int> onSelected,
  int Function(int choice)? countOf,
}) => [
  for (final (i, label) in downloadChoiceLabels(
    l10n,
    anime: anime,
  ).indexed) ...[
    if (i == nextDownloadCounts.length) null,
    ShioriMenuItem(
      label: label,
      detail: countOf == null || i < nextDownloadCounts.length
          ? null
          : (_) => Text('${countOf(i)}'),
      onSelected: () => onSelected(i),
    ),
  ],
];

class DownloadQuickMenu extends ConsumerWidget {
  final ItemType itemType;
  final Manga manga;
  final Future<void> Function(BuildContext context, List<Chapter> chapters)
  onDownload;

  const DownloadQuickMenu({
    super.key,
    required this.itemType,
    required this.manga,
    required this.onDownload,
  });

  List<Chapter> _listed({required bool unreadOnly}) => [
    for (final chapter in manga.getChapterListForReading(
      followSkipSettings: false,
      toDownload: true,
    ))
      if (!unreadOnly || chapter.isRead != true) chapter,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final anime = itemType == ItemType.anime;
    bool isUnread(int choice) => choice == nextDownloadCounts.length;
    Future<void> download(int choice) async {
      if (choice < nextDownloadCounts.length) {
        await queueNextDownloads(ProviderScope.containerOf(context), [
          manga,
        ], count: nextDownloadCounts[choice]);
        return;
      }
      final wanted = _listed(unreadOnly: isUnread(choice));
      if (wanted.isEmpty) {
        botToast(
          _listed(unreadOnly: false).isEmpty
              ? l10n.no_chapters_match_filters
              : anime
              ? l10n.no_unwatched_to_download
              : l10n.no_unread_to_download,
        );
        return;
      }
      await onDownload(context, wanted);
    }

    final queued = ref.watch(
      queuedTitlesProvider.select(
        (titles) => titles?.firstWhereOrNull((t) => t.manga.id == manga.id),
      ),
    );
    final actions = queued == null ? null : QueuedTitleActions(context, queued);
    final downloaded =
        ref.watch(downloadedChapterIdsProvider).asData?.value ?? const <int>{};

    return ShioriMenuButton(
      icon: Symbols.download_rounded,
      tooltip: l10n.download,
      items: [
        ...downloadMenuItems(
          l10n,
          anime: anime,
          onSelected: download,
          countOf: (choice) => _listed(unreadOnly: isUnread(choice))
              .where(
                (c) =>
                    c.locked == null &&
                    needsDownload(downloadRepository.getByChapterId(c.id)),
              )
              .length,
        ),
        null,
        if (actions != null) ...[
          if (actions.failed case final failed when failed.isNotEmpty)
            ShioriMenuItem(
              label: l10n.retry_failed,
              detail: (_) => Text('${failed.length}'),
              onSelected: actions.retry,
            ),
          ShioriMenuItem(
            label: l10n.cancel_all_for_this_series,
            detail: (_) => Text('${queued!.downloads.length}'),
            destructive: true,
            onSelected: actions.cancel,
          ),
        ],
        null,
        if (downloaded.isNotEmpty &&
            manga.chapters.any((c) => downloaded.contains(c.id)))
          ShioriMenuItem(
            label: l10n.sources_on_device(deviceWord(context)),
            detail: (_) => Consumer(
              builder: (_, ref, _) => Text(
                ref
                        .watch(titleDownloadBytesProvider(manga.id!))
                        .value
                        ?.formattedFileSize() ??
                    '…',
              ),
            ),
            onSelected: () => Navigator.push(
              context,
              createRoute(page: DownloadedTitleScreen(manga.id!, opens: false)),
            ),
          ),
      ],
    );
  }
}
