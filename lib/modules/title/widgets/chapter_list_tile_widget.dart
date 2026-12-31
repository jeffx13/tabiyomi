import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/downloads/widgets/queue_words.dart';
import 'package:mangayomi/modules/history/history_entry.dart';
import 'package:mangayomi/modules/reader_common/widgets/btn_chapter_list_dialog.dart'
    show isPictured;
import 'package:mangayomi/modules/reader_common/widgets/episode_picture.dart';
import 'package:mangayomi/modules/title/widgets/missing_chapters_label.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:mangayomi/services/reader/chapter_progress.dart';
import 'package:mangayomi/utils/chapter_gaps.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/haptics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/services/local_books/audio_title.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/title/audio_length.dart';
import 'package:mangayomi/modules/title/widgets/audio_rows.dart';
import 'package:mangayomi/modules/reader_common/word_place.dart';
import 'package:mangayomi/utils/duration_text.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/show_info_provider.dart';
import 'package:mangayomi/services/episode_match.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/utils/date.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/title/widgets/go_to_number_sheet.dart';
import 'package:mangayomi/modules/title/widgets/chapter_swipe.dart';
import 'package:mangayomi/modules/downloads/download_page_widget.dart';
import 'package:mangayomi/modules/widgets/locked_row.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

class ChapterListTileWidget extends ConsumerWidget {
  final Chapter chapter;
  final Manga manga;
  final List<Chapter> allChapters;
  final bool sourceExist;

  final bool spoiler;

  final AudioPart? part;

  final bool under;

  final bool here;

  final List<ChapterNumberRange> gap;

  const ChapterListTileWidget({
    required this.chapter,
    required this.manga,
    required this.allChapters,
    required this.sourceExist,
    this.spoiler = false,
    this.part,
    this.under = false,
    this.here = false,
    this.gap = const [],
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = l10nLocalizations(context)!;
    final isLongPressed = ref.watch(isLongPressedStateProvider);
    final selected = ref.watch(
      chaptersListStateProvider.select(
        (list) => list.any((c) => c.id == chapter.id),
      ),
    );
    final tokens = context.shiori;
    final c = tokens.color;
    final web = ref.episodeDetail(manga, chapter);
    final (said, listedFiller) = ref.watch(
      chapterFactsProvider(manga.id!).select(
        (facts) => (
          facts.bangumi[chapter.id]?.name,
          facts.filler.contains(chapter.id),
        ),
      ),
    );
    final filler = (chapter.isFiller ?? false) || listedFiller;
    final released = ref.released(manga, chapter);
    final trailer = chapter.isTrailer ?? false;
    final byNumber = ref.watch(
      chapterNumberDisplayProvider.select((ids) => ids.contains(manga.id)),
    );
    final pictured = part == null && isPictured(manga);
    final image = part != null ? null : ref.episodeImage(chapter, manga, web);
    final number = !pictured
        ? null
        : numberText(
            ChapterRecognition()
                .seasonAndNumberOf(manga.name ?? '', chapter)
                .$2,
          );
    var title = pictured && !byNumber
        ? _episodeTitle(
            l10n,
            web,
            said: said,
            number: image == null ? null : number,
          )
        : chapterDisplayName(chapter, manga, l10n, byNumber: byNumber);
    if (trailer) title = ChapterRecognition.withoutTrailerMark(title);
    title = part?.title ?? title;
    final locked = ref.watchLockOf(chapter);
    final here = this.here && locked == null;
    final share = part != null || isAudioTitle(manga)
        ? _heardOfRow()
        : isFinished(manga.itemType, chapter)
        ? null
        : shareDone(manga.itemType, chapter);
    final marks = [
      if (filler) ..._mark(context, Symbols.label_rounded, l10n.filler),
      if (trailer) ..._mark(context, Symbols.movie_rounded, l10n.trailer),
    ];
    final marked = part == null || !under && part!.index == 0;
    final record = ref.watch(
      pendingDownloadsProvider.select((records) => records.value?[chapter.id]),
    );
    final downloads =
        locked == null &&
        !isTv &&
        !(manga.isLocalArchive ?? false) &&
        showsDownload(ref, chapter, canFetch: sourceExist);
    final end = locked != null || downloads
        ? ShioriSpace.s16 - (chapterDownloadTarget - 24) / 2
        : ShioriSpace.s16;

    final row = ChapterSwipe(
      chapter: chapter,
      enabled: !isLongPressed && locked == null,
      builder: (context) {
        final isRead = part?.heard ?? chapter.isRead!;
        final bookmarked = marked && (chapter.isBookmarked ?? false);
        final flashed = ref.watch(
          flashedChapterProvider.select((id) => id == chapter.id),
        );
        final length = int.tryParse(chapter.duration ?? '') ?? 0;
        return AnimatedContainer(
          duration: ShioriMotion.of(context, ShioriMotion.standard),
          color: selected || flashed || here && !isLongPressed
              ? c.chosen
              : c.chosen.withValues(alpha: 0),
          child: Material(
            type: MaterialType.transparency,
            child: Semantics(
              enabled: locked == null,
              selected: selected,
              value: [
                isRead
                    ? manga.itemType.finished(l10n, heard: isAudioTitle(manga))
                    : manga.itemType.unfinished(
                        l10n,
                        heard: isAudioTitle(manga),
                      ),
                if (bookmarked) l10n.bookmarked,
              ].join(', '),
              child: InkWell(
                onTap: locked != null
                    ? null
                    : () => _handleInteraction(ref, context: context),
                onLongPress: locked != null
                    ? null
                    : () => _handleInteraction(ref, held: true),
                onSecondaryTap: locked != null
                    ? null
                    : () => _handleInteraction(ref),
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    start:
                        ShioriSpace.s16 *
                        (1 +
                            (chapter.depth ?? 0).clamp(0, 4) +
                            (under ? 1 : 0)),
                    end: end,
                    top: ShioriSpace.s8,
                    bottom: ShioriSpace.s8,
                  ),
                  child: LayoutBuilder(
                    builder: (context, box) => Row(
                      children: [
                        if (pictured)
                          LockedFaint(
                            locked: locked != null,
                            child: EpisodePicture(
                              image: image,
                              number: number,
                              width: min(124, (box.maxWidth + end) / 3),
                              blurred: spoiler && !isRead,
                              dimmed: isRead,
                              progress: isRead ? null : share,
                              length: length > 0
                                  ? Duration(milliseconds: length)
                                  : null,
                            ),
                          )
                        else
                          Container(
                            width: 3,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isRead || locked != null
                                  ? c.hairline
                                  : c.accent,
                              borderRadius: BorderRadius.circular(
                                ShioriShape.pill,
                              ),
                            ),
                          ),
                        const SizedBox(width: ShioriSpace.s12),
                        if (!pictured && image != null)
                          LockedFaint(
                            locked: locked != null,
                            child: _picture(image),
                          ),
                        Expanded(
                          child: LockedFaint(
                            locked: locked != null,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: tokens.text.row.copyWith(
                                    color: isRead ? c.fgMuted : c.fg,
                                    fontWeight: here ? FontWeight.w700 : null,
                                  ),
                                ),
                                if (chapter.description case final said?
                                    when part == null)
                                  Text(
                                    said,
                                    overflow: TextOverflow.ellipsis,
                                    style: tokens.text.meta.copyWith(
                                      color: c.fgMuted,
                                    ),
                                  ),
                                _secondLine(context, marks, record, () {
                                  final told = part == null
                                      ? _meta(
                                          context,
                                          ref,
                                          here: here,
                                          released: released,
                                          download: record,
                                        )
                                      : _partMeta(context, here: here);
                                  return [
                                    if (locked != null)
                                      (lockInWords(l10n, locked), false),
                                    ...told,
                                  ];
                                }),
                                if (here && !pictured && share != null)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: ShioriSpace.s4,
                                    ),
                                    child: ShioriProgressBar(
                                      value: share,
                                      height: 3,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (bookmarked)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: ShioriSpace.s8,
                            ),
                            child: Icon(
                              Symbols.bookmark_rounded,
                              fill: 1,
                              size: tokens.scaled(20),
                              color: c.accentInk,
                              semanticLabel: l10n.bookmarked,
                            ),
                          ),
                        if (selected)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: ShioriSpace.s8,
                            ),
                            child: Icon(
                              Symbols.check_circle_rounded,
                              fill: 1,
                              size: tokens.scaled(20),
                              color: c.accentInk,
                            ),
                          ),
                        if (locked != null)
                          const LockMark(box: chapterDownloadTarget)
                        else if (downloads)
                          IgnorePointer(
                            ignoring: isLongPressed,
                            child: ExcludeSemantics(
                              excluding: isLongPressed,
                              child: ChapterPageDownload(chapter: chapter),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    return gap.isEmpty
        ? row
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MissingNumbersLine(manga: manga, ranges: gap),
              row,
            ],
          );
  }

  String _episodeTitle(
    AppLocalizations l10n,
    EpisodeDetail? web, {
    required String? said,
    required String? number,
  }) {
    final name = episodeName(chapter, manga, web, said, l10n.localeName);
    if (name == null) return nameOfChapter(chapter, manga, l10n);
    return number == null || name == chapter.name ? name : '$number · $name';
  }

  double? _heardOfRow() {
    if (part case AudioPart(:final at?, :final start, :final end)) {
      final length = (end - start).inMilliseconds;
      return length <= 0 ? 0 : (at - start).inMilliseconds / length;
    }
    if (!here || part != null) return null;
    final length = int.tryParse(chapter.duration ?? '') ?? 0;
    final place = int.tryParse(chapter.lastPageRead ?? '') ?? 0;
    return length <= 0 || place <= 1000 ? null : place / length;
  }

  List<_Said> _partMeta(BuildContext context, {required bool here}) {
    final l10n = context.l10n;
    final (:start, :end, :at, index: _, title: _, heard: _) = part!;
    return [
      if (here) (l10n.you_are_here, false),
      if (end > start) (listeningTime(l10n, end - start), false),
      if (at != null && end > at)
        (l10n.audio_time_left(listeningTime(l10n, end - at)), false),
    ];
  }

  Widget _secondLine(
    BuildContext context,
    List<InlineSpan> marks,
    Download? download,
    List<_Said> Function() said,
  ) {
    final c = context.shiori.color;
    Widget line() {
      final words = said();
      if (marks.isEmpty && words.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text.rich(
          TextSpan(
            children: [
              ...marks,
              for (final (i, (text, failed)) in words.indexed) ...[
                if (i > 0) const TextSpan(text: ' · '),
                TextSpan(
                  text: text,
                  style: failed ? TextStyle(color: c.error.foreground) : null,
                ),
              ],
            ],
          ),
          style: context.shiori.text.meta.copyWith(color: c.fgMuted),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    return download == null
        ? line()
        : ListenableBuilder(
            listenable: queueChanges,
            builder: (context, _) => line(),
          );
  }

  List<InlineSpan> _mark(BuildContext context, IconData icon, String word) {
    final tokens = context.shiori;
    return [
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Icon(
          icon,
          fill: 1,
          size: tokens.scaled(16),
          color: tokens.color.accentInk,
        ),
      ),
      TextSpan(
        text: ' $word  ',
        style: TextStyle(color: tokens.color.fg, fontWeight: FontWeight.w700),
      ),
    ];
  }

  void _handleInteraction(
    WidgetRef ref, {
    BuildContext? context,
    bool held = false,
  }) {
    final isLongPressed = ref.read(isLongPressedStateProvider);
    if (isLongPressed) {
      if (held) selectionHaptic();
      if (held || HardwareKeyboard.instance.isShiftPressed) {
        ref
            .read(chaptersListStateProvider.notifier)
            .selectRange(chapter, allChapters);
      } else {
        ref.read(chaptersListStateProvider.notifier).update(chapter);
      }
    } else {
      if (context != null) {
        unawaited(_open(context));
      } else {
        selectionHaptic();
        ref.read(chaptersListStateProvider.notifier).update(chapter);
        ref.read(isLongPressedStateProvider.notifier).update(!isLongPressed);
      }
    }
  }

  Future<void> _open(BuildContext context) async {
    if (part case final part?) {
      tappedPlace = (chapter.id!, part.at ?? part.start);
    }
    await pushMangaReaderView(context: context, chapter: chapter);
  }

  List<_Said> _meta(
    BuildContext context,
    WidgetRef ref, {
    required bool here,
    required int? released,
    required Download? download,
  }) {
    final l10n = context.l10n;
    final local = manga.isLocalArchive ?? false;
    final audio = local && isAudioFile(chapter.archivePath ?? '')
        ? audioFileMeta(l10n, chapter)
        : null;
    final progress = audio != null || isFinished(manga.itemType, chapter)
        ? null
        : historyProgress(manga.itemType, chapter, l10n);
    return [
      if (here) (l10n.you_are_here, false),
      if (progress != null) (progress, false),
      if (download != null)
        (stateInWords(l10n, download, chapter), hasFailed(download))
      else if (!here && !local && released != null)
        (dateFormat('$released', ref: ref, context: context), false),
      for (final words in audio ?? const <String>[]) (words, false),
      if (!(chapter.isTrailer ?? false) &&
          (chapter.scanlator?.isNotEmpty ?? false))
        (chapter.scanlator!, false),
      if (chapter.downloadSize case final size?) (size, false),
    ];
  }

  Widget _picture(ImageProvider image) => Container(
    width: 50,
    height: 65,
    margin: const EdgeInsetsDirectional.only(end: ShioriSpace.s8),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(ShioriShape.cover),
      image: DecorationImage(
        image: image,
        fit: BoxFit.cover,
        onError: (_, _) {},
      ),
    ),
  );
}

typedef _Said = (String, bool);
