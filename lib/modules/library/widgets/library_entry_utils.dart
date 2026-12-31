import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/book_progress.dart';
import 'package:mangayomi/modules/library/providers/library_state_provider.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/title/widgets/manga_image_card_widget.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/local_books/file_scanner.dart'
    show localScanReportStateProvider;
import 'package:mangayomi/services/sync/storage/book_files.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/haptics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:mangayomi/modules/widgets/cover_view_widget.dart';
import 'package:mangayomi/modules/widgets/entry_badge_chip.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';

void handleLongOrSecondaryTap(bool isLongPressed, WidgetRef ref, Manga entry) {
  ref.read(mangasListStateProvider.notifier).update(entry);
  if (!isLongPressed) {
    selectionHaptic();
    ref.read(isLongPressedStateProvider.notifier).update(!isLongPressed);
  }
}

Future<void> onTapEntry({
  required bool isLongPressed,
  required WidgetRef ref,
  required BuildContext context,
  required Manga entry,
}) async {
  if (isLongPressed) {
    ref.read(mangasListStateProvider.notifier).update(entry);
    return;
  }

  final isLocalArchive = entry.isLocalArchive ?? false;
  final missing = ref
      .read(localScanReportStateProvider)
      .missingIds
      .contains(entry.id);
  final away = isLocalArchive && ref.read(booksAwayProvider).contains(entry.id);
  if (isLocalArchive &&
      entry.itemType == ItemType.novel &&
      (!missing || away)) {
    final chapter =
        resumeTargetFor(
          entry,
          incognito: ref.read(incognitoModeStateProvider),
        ) ??
        entry.getChapterListForReading().firstOrNull;
    if (chapter != null) {
      chapter.manga.value ??= entry;
      await pushMangaReaderView(context: context, chapter: chapter);
      return;
    }
  }
  await pushToMangaReaderDetail(
    ref: ref,
    archiveId: isLocalArchive ? entry.id : null,
    context: context,
    lang: entry.lang ?? '',
    mangaM: entry,
    source: entry.source ?? '',
    sourceId: entry.sourceId,
  );
}

int? percentInto(Manga entry) => isBookTitle(entry)
    ? switch (bookPercentRead(entry.chapters)) {
        final percent? when percent > 0 && percent < 100 => percent,
        _ => null,
      }
    : null;

class BookLine extends StatelessWidget {
  const BookLine(this.percent, {super.key});

  final int percent;

  static const double height = ShioriSpace.s8;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$percent%',
    child: ClipRRect(
      borderRadius: BorderRadius.circular(ShioriShape.pill),
      child: CoverProgressLine(value: percent / 100, color: Colors.white),
    ),
  );
}

class DownloadedBadge extends ConsumerWidget {
  const DownloadedBadge({super.key, required this.entry, this.tone});

  final Manga entry;
  final ShioriStatus? tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloaded =
        ref.watch(downloadedChapterIdsProvider).asData?.value ?? const <int>{};
    if (downloaded.isEmpty) return const SizedBox.shrink();
    final count = chapterRepository
        .idsByMangaId(entry.id)
        .where(downloaded.contains)
        .length;
    return count == 0
        ? const SizedBox.shrink()
        : EntryBadgeChip(
            sign: Symbols.download_rounded,
            label: '$count',
            semanticLabel: context.l10n.n_downloaded(count),
            tone: tone ?? context.shiori.color.downloaded,
          );
  }
}

class LibraryBadgeWidget extends ConsumerWidget {
  final Manga entry;
  final bool showLocal;

  final int unread;

  const LibraryBadgeWidget({
    super.key,
    required this.entry,
    required this.showLocal,
    required this.unread,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLocalArchive = entry.isLocalArchive ?? false;
    final hasLocal = showLocal && isLocalArchive;
    final (missing, elsewhere) = !isLocalArchive
        ? (false, false)
        : ref.watch(
            localScanReportStateProvider.select(
              (report) => (
                report.missingIds.contains(entry.id),
                report.elsewhereIds.contains(entry.id),
              ),
            ),
          );

    final away =
        isLocalArchive &&
        ref.watch(booksAwayProvider.select((ids) => ids.contains(entry.id)));

    final book = isBookTitle(entry) && entry.chapters.isNotEmpty;
    final unreadCount = book ? 0 : unread;
    final finished = book && isBookFinished(entry.chapters);

    if (!hasLocal && !missing && !away && unreadCount == 0 && !finished) {
      return const SizedBox.shrink();
    }

    final c = context.shiori.color;
    return Wrap(
      spacing: 2,
      runSpacing: 2,
      children: [
        if (away)
          EntryBadgeChip(
            label: context.l10n.book_in_storage_badge,
            icon: Symbols.cloud_rounded,
          )
        else if (elsewhere)
          EntryBadgeChip(label: context.l10n.local_elsewhere_badge)
        else if (missing)
          EntryBadgeChip(
            label: context.l10n.local_missing_badge,
            tone: c.error,
          ),
        if (hasLocal) EntryBadgeChip(label: context.l10n.local),
        if (unreadCount > 0)
          EntryBadgeChip(
            label: unreadCount.toString(),
            semanticLabel: entry.itemType == ItemType.anime
                ? context.l10n.n_unwatched(unreadCount)
                : context.l10n.n_unread(unreadCount),
            tone: c.unread,
          ),
        if (finished)
          EntryBadgeChip(label: context.l10n.book_is_finished, tone: c.unread),
      ],
    );
  }
}
