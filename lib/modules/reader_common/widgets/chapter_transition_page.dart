import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_interactive_region.dart';
import 'package:mangayomi/modules/reader_common/widgets/read_next_row.dart';
import 'package:mangayomi/utils/chapter_gaps.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';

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
            const SizedBox(height: ShioriSpace.s12),
            Text(
              l10n.return_to_the_list_of_chapters,
              style: context.shiori.caption,
              textAlign: TextAlign.center,
            ),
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

    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.2;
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
        const SizedBox(height: ShioriSpace.s12),
        Text(
          nextChapter != null
              ? l10n.continue_to_next_chapter
              : l10n.return_to_the_list_of_chapters,
          style: context.shiori.caption,
          textAlign: TextAlign.center,
        ),
        if (nextChapter == null) _readNext(),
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
                onPressed: () => Navigator.pop(context),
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
    final next = isPrimary ? nextChapter : null;
    final offline = next == null || next.archivePath != null
        ? null
        : downloadRepository.getByChapterId(next.id)?.isDownload == true;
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
        spacing: ShioriSpace.s4,
        children: [
          ShioriGroupLabel(
            label,
            maxLines: 2,
            color: isPrimary ? null : c.fgMuted,
            textAlign: TextAlign.center,
          ),
          Text(
            name,
            style: tokens.text.section.copyWith(color: c.fg),
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          if (isPrimary && _gap() > 0) ...[
            const SizedBox(height: ShioriSpace.s4),
            ShioriStatusChip(
              kind: ShioriStatusKind.error,
              icon: Symbols.warning_rounded,
              label: context.l10n.missing_chapters(_gap()),
            ),
          ],
          if (offline != null) ...[
            const SizedBox(height: ShioriSpace.s4),
            ShioriStatusChip(
              kind: offline
                  ? ShioriStatusKind.downloaded
                  : ShioriStatusKind.offline,
              icon: offline
                  ? Symbols.download_done_rounded
                  : Symbols.cloud_off_rounded,
              label: offline
                  ? context.l10n.downloaded
                  : context.l10n.not_downloaded,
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
            quarterTurns: readerMode.isVertical
                ? 1
                : readerMode.isRTL
                ? 2
                : 0,
            child: Icon(
              Symbols.last_page_rounded,
              color: c.fgMuted,
              size: tokens.scaled(24),
            ),
          ),
          Text(
            l10n.no_next_chapter,
            style: tokens.text.section.copyWith(color: c.fg),
            textAlign: TextAlign.center,
          ),
          Text(
            l10n.you_have_finished_reading,
            style: tokens.caption,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
