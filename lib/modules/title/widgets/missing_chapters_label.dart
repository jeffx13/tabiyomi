import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/chapter_gaps.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:shiori/shiori.dart';

class MissingChaptersLabel extends StatelessWidget {
  const MissingChaptersLabel({super.key, required this.manga});

  final Manga manga;

  @override
  Widget build(BuildContext context) {
    final ranges = manga.missingChapterRanges();
    if (ranges.isEmpty) return const SizedBox.shrink();
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(ShioriShape.badge),
        onTap: () => _showMissingChapters(context, manga),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: context.shiori.density.minTarget,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            child: Text(
              '\u00b7 ${context.l10n.n_missing(ranges.numberCount)}',
              style: context.shiori.caption,
            ),
          ),
        ),
      ),
    );
  }
}

class MissingNumbersLine extends StatelessWidget {
  const MissingNumbersLine({
    super.key,
    required this.manga,
    required this.ranges,
  });

  final Manga manga;

  final List<ChapterNumberRange> ranges;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final l10n = context.l10n;
    final (:first, :last) = ranges.first;
    final rule = Expanded(
      child: Divider(height: 1, color: tokens.color.hairline),
    );
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => _showMissingChapters(context, manga),
        child: Container(
          constraints: BoxConstraints(minHeight: tokens.density.minTarget),
          padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              spacing: ShioriSpace.s8,
              children: [
                rule,
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.7),
                  child: Text(
                    ranges.length == 1 && last - first > 1
                        ? l10n.numbers_missing_from_to('$first', '$last')
                        : l10n.numbers_missing(
                            formatChapterNumberRanges(ranges),
                          ),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tokens.caption,
                  ),
                ),
                Icon(
                  Symbols.info_rounded,
                  size: tokens.scaled(16),
                  color: tokens.color.fgMuted,
                ),
                rule,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _showMissingChapters(BuildContext context, Manga manga) {
  final l10n = context.l10n;
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => ShioriDialog(
      title: manga.itemType == ItemType.anime
          ? l10n.missing_episodes_title
          : l10n.missing_chapters_title,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: ShioriSpace.s12,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.4,
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                formatChapterNumberRanges(manga.missingChapterRanges()),
                style: dialogContext.shiori.text.section.copyWith(
                  color: dialogContext.shiori.color.fg,
                ),
              ),
            ),
          ),
          Text(
            manga.itemType == ItemType.anime
                ? l10n.missing_episodes_info
                : l10n.missing_chapters_info,
            style: dialogContext.shiori.text.meta.copyWith(
              color: dialogContext.shiori.color.fgMuted,
            ),
          ),
        ],
      ),
      actions: [
        ShioriButton(
          label: l10n.close,
          onPressed: () => Navigator.pop(dialogContext),
        ),
      ],
    ),
  );
}
