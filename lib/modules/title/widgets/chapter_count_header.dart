import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/widgets/add_torrent_dialog.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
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
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:shiori/shiori.dart';

class ChapterCountHeader extends ConsumerWidget {
  const ChapterCountHeader({
    super.key,
    required this.manga,
    required this.listed,
    required this.isLocalArchive,
    required this.current,
    required this.onCurrent,
    required this.onNumber,
    required this.onSort,
  });

  final Manga manga;

  final int listed;
  final bool isLocalArchive;

  final Chapter? current;

  final VoidCallback onCurrent;

  final VoidCallback? onNumber;

  final VoidCallback? onSort;

  String _jumpLabel(AppLocalizations l10n, {required bool episodes}) {
    final number = numberText(
      ChapterRecognition().seasonAndNumberOf(manga.name ?? '', current!).$2,
    );
    return number == null
        ? episodes
              ? l10n.current_episode
              : l10n.current_chapter
        : l10n.go_to_number(number);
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final audio = isAudioTitle(manga);
    final episodes = manga.itemType == ItemType.anime && !audio;
    final total = withoutTrailers(manga.chapters).length;
    final count = Text(
      audio
          ? audioTitleProgress(l10n, manga.chapters)
          : listed < total
          ? l10n.shown_of_all(listed, total)
          : countOfChapters(l10n, manga.itemType, total),
      style: context.shiori.text.section.copyWith(
        color: context.shiori.color.fg,
      ),
    );
    final byNumber = episodes ? l10n.go_to_episode : l10n.go_to_chapter;
    final ask = audio ? null : onNumber;
    final jumps = current != null && (!audio || manga.chapters.length > 5);
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: ShioriSpace.s16,
        end: ShioriSpace.s16 - ShioriRoundButton.around,
      ),
      child: Row(
        spacing: ShioriSpace.s8 - 2 * ShioriRoundButton.around,
        children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: ShioriSpace.s8,
              children: [
                if (ask == null)
                  count
                else
                  Semantics(
                    button: true,
                    onTapHint: byNumber,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(ShioriShape.badge),
                      onTap: ask,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: ShioriSpace.s8,
                        ),
                        child: count,
                      ),
                    ),
                  ),
                MissingChaptersLabel(manga: manga),
              ],
            ),
          ),
          if (isLocalArchive)
            ShioriRoundButton(
              icon: Symbols.add_rounded,
              label: audio
                  ? l10n.add_files
                  : episodes
                  ? l10n.add_episodes
                  : l10n.add_chapters,
              onPressed: () => _addChapters(context, ref),
            ),
          if (jumps)
            ShioriRoundButton(
              icon: Symbols.tag_rounded,
              label: _jumpLabel(l10n, episodes: episodes),
              onPressed: onCurrent,
              onLongPress: ask,
              holdLabel: ask == null ? null : byNumber,
            )
          else if (ask != null)
            ShioriRoundButton(
              icon: Symbols.tag_rounded,
              label: byNumber,
              onPressed: ask,
            ),
          if (onSort != null)
            OffWhileSelecting(
              selecting: ref.watch(isLongPressedStateProvider),
              child: ShioriRoundButton(
                icon: Symbols.swap_vert_rounded,
                label: '${l10n.sort_and_display} \u00b7 ${_order(ref, l10n)}',
                onPressed: onSort,
              ),
            ),
        ],
      ),
    );
  }
}
