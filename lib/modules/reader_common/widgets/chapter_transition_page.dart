import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/reader_common/open_title_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_interactive_region.dart';
import 'package:mangayomi/modules/reader_common/widgets/read_next_row.dart';
import 'package:mangayomi/utils/chapter_gaps.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';

class ChapterTransitionPage extends ConsumerWidget {
  final Chapter currentChapter;
  final Chapter? nextChapter;
  final String mangaName;
  final ReaderMode readerMode;

  const ChapterTransitionPage({
    super.key,
    required this.currentChapter,
    required this.nextChapter,
    required this.mangaName,
    required this.readerMode,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(chapterNumberDisplayProvider);
    return Container(
      color: context.shiori.color.ink0,
      child: !readerMode.isVertical
          ? _buildHorizontalScaffold(context)
          : nextChapter != null
          ? _buildVerticalScaffold(context)
          : _buildVerticalEnd(context),
    );
  }

  Widget _buildVerticalScaffold(BuildContext context) {
    return Center(
      child: LayoutBuilder(
        builder: (context, constraints) {
          return FittedBox(
            fit: BoxFit.scaleDown,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth.clamp(100.0, 480.0),
              ),
              child: Padding(
                padding: const EdgeInsets.all(ShioriSpace.s24),
                child: _buildVerticalLayout(context),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildVerticalEnd(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: _endPadding,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: _buildVerticalLayout(context),
      ),
    ),
  );

  EdgeInsets get _endPadding =>
      const EdgeInsets.all(ShioriSpace.s24)
          .copyWith(bottom: nextChapter == null ? ShioriSpace.s48 * 1.5 : null);

  Widget _buildHorizontalScaffold(BuildContext context) {
    // A FittedBox would give the Row an unbounded width
    final screenWidth = MediaQuery.of(context).size.width;
    return Center(
      child: SizedBox(
        width: screenWidth,
        child: SingleChildScrollView(
          padding: _endPadding,
          child: _buildHorizontalLayout(context),
        ),
      ),
    );
  }

  Widget _buildVerticalLayout(BuildContext context) {
    final l10n = context.l10n;
    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(
            Symbols.auto_stories_rounded,
            size: 48,
            color: context.shiori.color.accentInk,
          ),
          const SizedBox(height: ShioriSpace.s24),
          Text(
            l10n.end_of_chapter,
            style: context.shiori.text.screenTitle.copyWith(
              color: context.shiori.color.fg,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: ShioriSpace.s16),
          _buildChapterCard(
            context,
            label: l10n.chapter_completed,
            name: _name(context, currentChapter),
            isPrimary: false,
          ),
          const SizedBox(height: ShioriSpace.s16),
          Icon(
            fill: 1,
            nextChapter != null
                ? Symbols.keyboard_arrow_down_rounded
                : Symbols.check_circle_rounded,
            size: 32,
            color: nextChapter != null
                ? context.shiori.color.accentInk
                : context.shiori.color.fgMuted,
          ),
          const SizedBox(height: ShioriSpace.s16),
          if (nextChapter != null) ...[
            _buildChapterCard(
              context,
              label: l10n.next_chapter,
              name: _name(context, nextChapter!),
              isPrimary: true,
            ),
            const SizedBox(height: ShioriSpace.s24),
            _action(context),
            const SizedBox(height: ShioriSpace.s12),
            Text(
              l10n.continue_to_next_chapter,
              style: context.shiori.caption,
              textAlign: TextAlign.center,
            ),
          ] else ...[
            _buildEndOfMangaCard(context),
            const SizedBox(height: ShioriSpace.s24),
            _action(context),
            _readNext(),
          ],
        ],
      ),
    );
  }

  Widget _buildHorizontalLayout(BuildContext context) {
    final l10n = context.l10n;

    final Widget currentCard = _buildChapterCard(
      context,
      label: l10n.chapter_completed,
      name: _name(context, currentChapter),
      isPrimary: false,
    );

    final scale = MediaQuery.textScalerOf(context).scale(1);
    final stacked =
        scale > 1.2 || MediaQuery.sizeOf(context).width < 330 * scale;
    final direction = readerMode.isVertical ? null : TextDirection.ltr;
    final Widget arrowIcon = Icon(
      fill: 1,
      nextChapter == null
          ? Symbols.check_circle_rounded
          : stacked
          ? Symbols.keyboard_arrow_down_rounded
          : readerMode.isRTL
          ? Symbols.keyboard_arrow_left_rounded
          : Symbols.keyboard_arrow_right_rounded,
      textDirection: direction,
      size: 36,
      color: nextChapter != null
          ? context.shiori.color.accentInk
          : context.shiori.color.fgMuted,
    );

    final Widget nextCard = nextChapter != null
        ? _buildChapterCard(
            context,
            label: l10n.next_chapter,
            name: _name(context, nextChapter!),
            isPrimary: true,
          )
        : _buildEndOfMangaCard(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (MediaQuery.sizeOf(context).height > 480) ...[
          Icon(
            Symbols.auto_stories_rounded,
            size: 40,
            color: context.shiori.color.accentInk,
          ),
          const SizedBox(height: ShioriSpace.s16),
        ],
        Text(
          l10n.end_of_chapter,
          style: context.shiori.text.screenTitle.copyWith(
            color: context.shiori.color.fg,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: ShioriSpace.s24),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [currentCard, arrowIcon, nextCard],
                  )
                : IntrinsicHeight(
                    child: Row(
                      textDirection: direction,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: ShioriSpace.s4,
                      children: [
                        Expanded(
                          child: readerMode.isRTL ? nextCard : currentCard,
                        ),
                        Center(child: arrowIcon),
                        Expanded(
                          child: readerMode.isRTL ? currentCard : nextCard,
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        const SizedBox(height: ShioriSpace.s24),
        _action(context),
        if (nextChapter == null)
          _readNext()
        else ...[
          const SizedBox(height: ShioriSpace.s12),
          Text(
            l10n.continue_to_next_chapter,
            style: context.shiori.caption,
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }

  Widget _readNext() => switch (currentChapter.manga.value) {
    final manga? => ReadNextRow(
      after: manga,
      frame: (row) => Padding(
        padding: const EdgeInsets.only(top: ShioriSpace.s24),
        child: row,
      ),
    ),
    null => const SizedBox.shrink(),
  };

  int _gap() {
    final next = nextChapter;
    if (next == null) return 0;
    return missingNumbersBetween(
      mangaName,
      currentChapter,
      next,
      currentChapter.manga.value?.chapters ?? const <Chapter>[],
    ).numberCount;
  }

  void _openNext(BuildContext context) {
    ReaderChapterNavigation.markNavigatingToChapter();
    pushReplacementMangaReaderView(context: context, chapter: nextChapter!);
  }

  Widget _action(BuildContext context) {
    final l10n = context.l10n;
    return ReaderInteractiveRegion(
      child: Center(
        child: nextChapter != null
            ? ShioriButton(
                icon: Symbols.skip_next_rounded,
                label: l10n.next_chapter,
                onPressed: () => _openNext(context),
              )
            : ShioriButton.secondary(
                icon: Symbols.arrow_back_rounded,
                label: l10n.back_to_series,
                onPressed: () => openTitlePage(
                  context,
                  currentChapter.mangaId ?? currentChapter.manga.value!.id!,
                ),
              ),
      ),
    );
  }

  String _name(BuildContext context, Chapter chapter) {
    final manga = chapter.manga.value ?? currentChapter.manga.value;
    if ((chapter.name?.isNotEmpty ?? false) && manga != null) {
      return chapterDisplayName(
        chapter,
        manga,
        context.l10n,
        byNumber: ProviderScope.containerOf(
          context,
          listen: false,
        ).read(chapterNumberDisplayProvider).contains(manga.id),
      );
    }
    if (chapter.name?.isNotEmpty ?? false) return chapter.name!;
    final word = context.l10n.chapter;
    return word.isEmpty ? word : word[0].toUpperCase() + word.substring(1);
  }

  Widget _buildChapterCard(
    BuildContext context, {
    required String label,
    required String name,
    required bool isPrimary,
  }) {
    final tokens = context.shiori;
    final c = tokens.color;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s8,
        vertical: ShioriSpace.s12,
      ),
      decoration: BoxDecoration(
        color: isPrimary
            ? c.accent.withValues(alpha: Alphas.accentTint)
            : c.ink1,
        borderRadius: BorderRadius.circular(ShioriShape.card),
        border: Border.all(
          color: isPrimary
              ? c.accent.withValues(alpha: Alphas.hairline * 2)
              : c.hairline,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ShioriGroupLabel(
            label,
            maxLines: 2,
            color: isPrimary ? null : c.fgMuted,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: ShioriSpace.s4),
          Text(
            name,
            style: tokens.text.section.copyWith(color: c.fg),
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          if (isPrimary) _DownloadState(nextChapter!, after: currentChapter),
          if (isPrimary && _gap() > 0) ...[
            const SizedBox(height: ShioriSpace.s8),
            ShioriStatusChip(
              kind: ShioriStatusKind.error,
              icon: Symbols.warning_rounded,
              label: context.l10n.missing_chapters(_gap()),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEndOfMangaCard(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final c = tokens.color;
    final manga = currentChapter.manga.value;
    final heldBack = manga?.holdsBackAfter(currentChapter) ?? false;
    final locked = switch (manga?.lockedAfter(currentChapter)) {
      final next? => lockedNextInWords(l10n, manga!, next),
      null => null,
    };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s16,
        vertical: ShioriSpace.s12,
      ),
      decoration: BoxDecoration(
        color: c.ink2,
        borderRadius: BorderRadius.circular(ShioriShape.card),
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: ShioriSpace.s4,
        children: [
          RotatedBox(
            quarterTurns: locked != null
                ? 0
                : readerMode.isVertical
                ? 1
                : readerMode.isRTL
                ? 2
                : 0,
            child: Icon(
              locked == null ? Symbols.last_page_rounded : Symbols.lock_rounded,
              color: c.fgMuted,
              size: tokens.scaled(24),
            ),
          ),
          Text(
            locked?.title ??
                (heldBack ? l10n.no_more_downloaded : l10n.no_next_chapter),
            style: tokens.text.section.copyWith(color: c.fg),
            textAlign: TextAlign.center,
          ),
          Text(
            locked?.detail ??
                (heldBack
                    ? l10n.mode_is_on(l10n.downloaded_only)
                    : l10n.you_have_finished_reading),
            style: tokens.caption,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _DownloadState extends ConsumerWidget {
  const _DownloadState(this.chapter, {required this.after});

  final Chapter chapter;
  final Chapter after;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = chapter.id;
    if (id == null) return const SizedBox.shrink();
    ref
      ..watch(
        downloadedChapterIdsProvider.select((ids) => ids.value?.contains(id)),
      )
      ..watch(
        pendingDownloadsProvider.select(
          (records) => records.value?[id]?.isStartDownload,
        ),
      );
    return ListenableBuilder(
      listenable: downloadHeldChanges,
      builder: (context, _) => _line(context, id),
    );
  }

  Widget _line(BuildContext context, int id) {
    final l10n = context.l10n;
    final record = downloadRepository.getById(id);
    final IconData icon;
    final String words;
    if (record?.isDownload ?? false) {
      icon = Symbols.check_circle_rounded;
      words = l10n.downloaded;
    } else if (record != null && !hasFailed(record)) {
      icon = Symbols.download_rounded;
      words =
          downloadHeldBy(l10n, record, chapter) ?? l10n.background_downloading;
    } else if (downloadRepository.getByChapterId(after.id)?.isDownload ??
        false) {
      icon = Symbols.cloud_rounded;
      words = l10n.not_downloaded;
    } else {
      return const SizedBox.shrink();
    }
    final color = context.shiori.color.fgMuted;
    return Padding(
      padding: const EdgeInsets.only(top: ShioriSpace.s8),
      child: Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s4),
                child: Icon(icon, size: 16, fill: 1, color: color),
              ),
            ),
            TextSpan(text: words),
          ],
        ),
        style: context.shiori.caption,
        textAlign: TextAlign.center,
      ),
    );
  }
}
