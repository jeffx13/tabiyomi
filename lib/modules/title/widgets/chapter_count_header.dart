import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/widgets/add_torrent_dialog.dart';
import 'package:mangayomi/modules/title/audio_length.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/title/widgets/chapter_sort_labels.dart';
import 'package:mangayomi/modules/widgets/bottom_select_bar.dart';
import 'package:mangayomi/services/local_books/audio_title.dart';
import 'package:mangayomi/modules/title/widgets/missing_chapters_label.dart';
import 'package:mangayomi/modules/title/widgets/split_chapters_dialog.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:mangayomi/utils/chapter_order.dart';
import 'package:mangayomi/utils/chapter_gaps.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:shiori/shiori.dart';

class ChapterCountHeader extends ConsumerWidget {
  final Manga manga;
  final int chapterLength;
  final bool isLocalArchive;

  final Chapter? current;
  final VoidCallback? onJumpToCurrent;

  final VoidCallback? onSort;

  final VoidCallback? onNumber;

  const ChapterCountHeader({
    super.key,
    required this.manga,
    required this.chapterLength,
    required this.isLocalArchive,
    this.current,
    this.onJumpToCurrent,
    this.onSort,
    this.onNumber,
  });

  String _jumpLabel(AppLocalizations l10n, bool episodes) {
    final number = current == null
        ? null
        : ChapterRecognition().seasonAndNumberOf(manga.name ?? '', current!).$2;
    if (number == null || number >= ChapterRecognition.largestChapterNumber) {
      return episodes ? l10n.current_episode : l10n.current_chapter;
    }
    return l10n.go_to_number(
      number == number.truncate() ? '${number.truncate()}' : '$number',
    );
  }

  Future<void> _addChapters(BuildContext context, WidgetRef ref) async {
    if (manga.source == "torrent") {
      addTorrent(context, manga: manga);
      return;
    }
    try {
      final ask =
          manga.itemType == ItemType.novel &&
          await folderOfTitle(manga) == null;
      if (!context.mounted) return;
      final splitChapters = ask ? await showSplitChaptersDialog(context) : true;
      if (!context.mounted || splitChapters == null) return;
      final result = await ref.read(
        importArchivesFromFileProvider(
          itemType: manga.itemType,
          manga,
          splitChapters: splitChapters,
        ).future,
      );
      reportImport(result);
    } catch (e, stack) {
      toastError(e, stack: stack, source: 'add chapters');
    }
  }

  String _order(WidgetRef ref, AppLocalizations l10n) {
    final sort = ref.watch(sortChapterStateProvider(mangaId: manga.id!));
    final picked = ChapterSortBy.values.elementAtOrNull(sort.index!);
    final shown =
        picked != null &&
            chapterSortApplies(picked, manga.name ?? '', manga.chapters)
        ? picked
        : ChapterSortBy.order;
    return shown.direction(l10n, ascending: sort.reverse!);
  }

  static double _textWidth(BuildContext context, String text, TextStyle style) {
    var drawn = DefaultTextStyle.of(context).style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      drawn = drawn.copyWith(fontWeight: FontWeight.bold);
    }
    final painter = TextPainter(
      text: TextSpan(text: text, style: drawn),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  bool _wordsFit(
    BuildContext context, {
    required double width,
    required String count,
    required String? jump,
    required bool add,
    String? addWords,
    required String? order,
    required int missing,
  }) {
    final tokens = context.shiori;
    final label = tokens.text.row.copyWith(fontWeight: FontWeight.w700);
    double button(String text, {bool icon = false}) => math.max(
      tokens.density.minTarget,
      _textWidth(context, text, label) +
          2 * ShioriSpace.s16 +
          (icon ? tokens.scaled(20) + ShioriSpace.s8 : 0),
    );
    var counted = _textWidth(context, count, tokens.text.section);
    if (missing > 0) {
      final l10n = context.l10n;
      counted = math.max(
        counted,
        _textWidth(
              context,
              manga.itemType == ItemType.anime
                  ? l10n.missing_episodes(missing)
                  : l10n.missing_chapters(missing),
              tokens.text.meta,
            ) +
            ShioriSpace.s4 +
            tokens.scaled(14),
      );
    }
    final buttons = [
      if (jump != null) button(jump),
      if (addWords != null)
        button(addWords, icon: true)
      else if (add)
        tokens.density.minTarget,
      order == null ? tokens.density.minTarget : button(order, icon: true),
    ];
    return buttons.fold(
              counted + 3 * ShioriSpace.s8,
              (sum, wide) => sum + wide,
            ) +
            (buttons.length - 1) * ShioriSpace.s8 <=
        width;
  }

  Widget _sortButton(
    BuildContext context,
    String order, {
    required bool words,
  }) {
    final said = '${context.l10n.sort_and_display} · $order';
    const arrows = Symbols.swap_vert_rounded;
    if (!words) {
      return IconButton(
        tooltip: said,
        onPressed: onSort,
        icon: const Icon(arrows),
      );
    }
    return Tooltip(
      message: said,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: said,
        onTap: onSort,
        excludeSemantics: true,
        child: ShioriButton.quiet(
          label: order,
          icon: arrows,
          iconAtEnd: true,
          onPressed: onSort,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context)!;
    final isAnime = manga.itemType == ItemType.anime;
    final isAudio = isAudioTitle(manga);
    final total = withoutTrailers(manga.chapters).length;
    String counted(int length) => isAudio
        ? audioTitleProgress(l10n, manga.chapters)
        : length < total
        ? l10n.shown_of_all(length, total)
        : countOfChapters(l10n, manga.itemType, length);
    final all = counted(total);
    final missing = manga.missingChapterRanges();
    final section = context.shiori.text.section.copyWith(
      color: context.shiori.color.fg,
    );
    final count = Padding(
      padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _tappable(
            context,
            isAudio ? null : onNumber,
            isAnime ? l10n.go_to_episode : l10n.go_to_chapter,
            Stack(
              children: [
                _room(Text(all, style: section)),
                Text(counted(chapterLength), style: section),
              ],
            ),
          ),
          MissingChaptersLabel(manga: manga, ranges: missing),
        ],
      ),
    );
    final jump = current == null || isAudio && manga.chapters.length <= 5
        ? null
        : _jumpLabel(l10n, isAnime && !isAudio);
    final add = !isLocalArchive
        ? null
        : isAudio
        ? l10n.add_files
        : isAnime
        ? l10n.add_episodes
        : l10n.add_chapters;
    final order = onSort == null ? null : _order(ref, l10n);
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: context.shiori.density.minTarget,
        minWidth: double.infinity,
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: ShioriSpace.s8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final words =
                order != null &&
                _wordsFit(
                  context,
                  width: constraints.maxWidth,
                  count: all,
                  jump: jump,
                  add: add != null,
                  addWords: isAudio ? add : null,
                  order: order,
                  missing: missing.numberCount,
                );
            final addSaid =
                isAudio &&
                add != null &&
                (words ||
                    _wordsFit(
                      context,
                      width: constraints.maxWidth,
                      count: all,
                      jump: jump,
                      add: true,
                      addWords: add,
                      order: null,
                      missing: missing.numberCount,
                    ));
            return Wrap(
              alignment: WrapAlignment.spaceBetween,
              runAlignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                count,
                if (jump != null || add != null || order != null)
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: ShioriSpace.s8,
                    children: [
                      if (jump != null)
                        onJumpToCurrent == null
                            ? _room(
                                ShioriButton.quiet(
                                  label: jump,
                                  onPressed: null,
                                ),
                              )
                            : ShioriButton.quiet(
                                label: jump,
                                onPressed: onJumpToCurrent,
                              ),
                      if (addSaid)
                        ShioriButton.quiet(
                          label: add,
                          icon: Symbols.add_rounded,
                          onPressed: () => _addChapters(context, ref),
                        )
                      else if (add != null)
                        IconButton(
                          tooltip: add,
                          onPressed: () => _addChapters(context, ref),
                          icon: const Icon(Symbols.add_rounded),
                        ),
                      if (order != null)
                        Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: words ? 0 : ShioriSpace.s4,
                          ),
                          child: Consumer(
                            builder: (context, ref, child) => OffWhileSelecting(
                              selecting: ref.watch(isLongPressedStateProvider),
                              child: child!,
                            ),
                            child: _sortButton(context, order, words: words),
                          ),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _tappable(
    BuildContext context,
    VoidCallback? onTap,
    String hint,
    Widget count,
  ) => onTap == null
      ? count
      : Semantics(
          button: true,
          onTapHint: hint,
          child: InkWell(
            borderRadius: BorderRadius.circular(ShioriShape.badge),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s8),
              child: count,
            ),
          ),
        );

  static Widget _room(Widget child) => Visibility(
    visible: false,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: child,
  );
}
