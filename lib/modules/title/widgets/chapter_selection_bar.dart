import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/services/library_removal.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/main_view/widgets/listening_bar.dart';
import 'package:mangayomi/modules/title/chapter_bulk_actions.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/widgets/bottom_select_bar.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/local_books/audio_title.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

class ChapterSelectionBar extends ConsumerWidget {
  const ChapterSelectionBar({
    super.key,
    required this.manga,
    required this.itemType,
    required this.isLocalArchive,
    required this.onDownload,
  });

  final Manga manga;
  final ItemType itemType;
  final bool isLocalArchive;
  final Future<void> Function(BuildContext context, List<Chapter> chapters)
  onDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLongPressed = ref.watch(isLongPressedStateProvider);
    final chap = ref.watch(chaptersListStateProvider);
    final heard = isAudioTitle(manga);
    final bookmark =
        chap.isEmpty || !chap.every((c) => c.isBookmarked ?? false);
    final markAsRead = bulkChapterTargetReadState(chap);
    bool checkFirstBookmarked = !bookmark;
    bool checkReadBookmarked = !markAsRead;
    final l10n = l10nLocalizations(context)!;
    final downloadedIds =
        ref.watch(downloadedChapterIdsProvider).asData?.value ?? const <int>{};
    final isDownloaded = chap
        .where((c) => downloadedIds.contains(c.id))
        .toSet();
    final pending = ref.watch(pendingDownloadsProvider).asData?.value;
    final withDownload = {
      ...isDownloaded,
      for (final c in chap)
        if (pending?.containsKey(c.id) ?? false) c,
    };
    final before = <Chapter>[];
    if (chap.length == 1) {
      final all = manga.chaptersInOrder();
      final at = all.indexWhere((c) => c.id == chap.single.id);
      before.addAll(all.take(max(at, 0)).where((c) => !(c.isRead ?? false)));
    }
    final selection = BottomSelectBar(
      isVisible: isLongPressed,
      actions: [
        ShioriBarAction(
          id: 'bookmark',
          label: checkFirstBookmarked ? l10n.bar_unbookmark : l10n.bookmark,
          tooltip: checkFirstBookmarked ? l10n.remove_bookmark : null,
          icon: Icon(
            checkFirstBookmarked
                ? Symbols.bookmark_remove_rounded
                : Symbols.bookmark_add_rounded,
          ),
          onPressed: () {
            final chapters = ref
                .read(chaptersListStateProvider.notifier)
                .fresh(manga);
            final List<Chapter> updatedChapters = [];
            final now = DateTime.now().millisecondsSinceEpoch;
            for (var chapter in chapters) {
              chapter.setBookmarked(bookmark);
              chapter.updatedAt = now;
              chapter.manga.value = manga;
              updatedChapters.add(chapter);
            }
            chapterRepository.putAllWithManga(updatedChapters, manga);
            ref.read(isLongPressedStateProvider.notifier).update(false);
            ref.read(chaptersListStateProvider.notifier).clear();
          },
        ),
        ShioriBarAction(
          id: 'mark',
          label: itemType.markShort(l10n, read: markAsRead, heard: heard),
          tooltip: itemType.markAs(l10n, read: markAsRead, heard: heard),
          icon: Icon(
            checkReadBookmarked
                ? Symbols.remove_done_rounded
                : Symbols.done_all_rounded,
          ),
          onPressed: () => _mark(
            context,
            ref,
            ref.read(chaptersListStateProvider.notifier).fresh(manga),
            read: markAsRead,
          ),
        ),
        ShioriBarAction(
          id: 'previous',
          label: l10n.bar_mark_previous,
          tooltip: itemType.markPrevious(l10n, heard: heard),
          icon: const Icon(Symbols.done_rounded),
          onPressed: before.isEmpty
              ? null
              : () => _mark(context, ref, before, read: true),
        ),
        if (sourceRepository.hasSourceOf(manga) && !isTv)
          ShioriBarAction(
            id: 'download',
            label: l10n.download,
            icon: const Icon(Symbols.download_rounded),
            onPressed: isDownloaded.length == chap.length
                ? null
                : () async {
                    await onDownload(
                      context,
                      ref.read(chaptersListStateProvider.notifier).fresh(manga),
                    );
                    ref.read(isLongPressedStateProvider.notifier).update(false);
                    ref.read(chaptersListStateProvider.notifier).clear();
                  },
          ),
        ShioriBarAction(
          id: 'delete',
          label: l10n.delete,
          icon: const Icon(Symbols.delete_rounded),
          onPressed: isLocalArchive
              ? () => _askToRemove(context, ref, withDownload)
              : withDownload.isEmpty
              ? null
              : () async {
                  final container = ProviderScope.containerOf(
                    context,
                    listen: false,
                  );
                  await deleteDownloadsWithUndo([
                    ...withDownload,
                  ], settled: () => restartQueue(container));
                  if (!context.mounted) return;
                  ref.read(isLongPressedStateProvider.notifier).update(false);
                  ref.read(chaptersListStateProvider.notifier).clear();
                },
        ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!isLongPressed) const ListeningBar(lowest: true),
        selection,
      ],
    );
  }

  Future<void> _askToRemove(
    BuildContext context,
    WidgetRef ref,
    Set<Chapter> withDownload,
  ) async {
    final l10n = context.l10n;
    final selectedChapters = ref.read(chaptersListStateProvider);
    final totalChapters = manga.chapters.length;
    final isLastChapters = selectedChapters.length == totalChapters;
    final warningMessage = itemType == ItemType.anime && !isAudioTitle(manga)
        ? l10n.delete_all_episodes_warning(totalChapters)
        : l10n.delete_all_chapters_warning(totalChapters);
    final bar = context;
    final withFiles =
        isLastChapters &&
        manga.isImported &&
        (await keptCopies([manga])).isNotEmpty;
    if (!context.mounted) return;
    var deleteFiles = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => ShioriDialog(
          title: l10n.delete_chapters,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ShioriSpace.s8,
            children: [
              Text(
                isLastChapters
                    ? warningMessage
                    : manga.isImported
                    ? l10n.imported_chapters_files_stay
                    : l10n.local_chapters_files_stay,
                style: isLastChapters
                    ? TextStyle(color: context.shiori.color.error.foreground)
                    : null,
              ),
              if (withFiles)
                ShioriSwitchRow(
                  title: l10n.also_delete_files,
                  value: deleteFiles,
                  onChanged: (v) => setState(() => deleteFiles = v),
                )
              else if (isLastChapters)
                Text(l10n.files_stay),
            ],
          ),
          actions: [
            ShioriButton.quiet(
              label: l10n.cancel,
              onPressed: () => Navigator.pop(context),
            ),
            ShioriButton(
              label: l10n.delete,
              destructive: true,
              onPressed: () async {
                final navigator = Navigator.of(context);
                if (!isLastChapters) {
                  final idsToDelete = selectedChapters
                      .map((c) => c.id!)
                      .toList();
                  await chapterRepository.deleteAll(idsToDelete);
                }
                for (final chapter in withDownload) {
                  await chapter.deleteDownloadedFiles();
                }
                if (!bar.mounted) return;
                ref.read(isLongPressedStateProvider.notifier).update(false);
                ref.read(chaptersListStateProvider.notifier).clear();
                navigator.pop();
                if (isLastChapters) {
                  navigator.pop();
                  Future.delayed(const Duration(milliseconds: 350), () async {
                    final copies = await keptCopies([if (deleteFiles) manga]);
                    await mangaRepository.wipeMangas([manga]);
                    deleteKeptCopies(copies);
                  });
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _mark(
    BuildContext context,
    WidgetRef ref,
    List<Chapter> chapters, {
    required bool read,
  }) {
    markWithUndo(
      ProviderScope.containerOf(context, listen: false),
      chapters,
      read: read,
      said: (l10n) =>
          itemType.markedAs(l10n, read: read, heard: isAudioTitle(manga)),
    );
    ref.read(isLongPressedStateProvider.notifier).update(false);
    ref.read(chaptersListStateProvider.notifier).clear();
  }
}
