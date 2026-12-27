import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/title/detail_overflow_actions.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/chapter_removal.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class UnlistedChaptersLine extends StatefulWidget {
  const UnlistedChaptersLine({super.key, required this.manga});

  final Manga manga;

  @override
  State<UnlistedChaptersLine> createState() => _UnlistedChaptersLineState();
}

class _UnlistedChaptersLineState extends State<UnlistedChaptersLine> {
  late final _offered = {
    for (final chapter in unlistedChapters(widget.manga)) chapter.id,
  };

  bool _isBack(Chapter c) =>
      _offered.contains(c.id) && !(c.isUnlisted ?? false);

  @override
  Widget build(BuildContext context) {
    if (_offered.isEmpty) return const SizedBox.shrink();
    final manga = widget.manga;
    final gone = [
      for (final chapter in unlistedChapters(manga))
        if (_offered.contains(chapter.id)) chapter,
    ];
    final back = gone.isNotEmpty ? 0 : manga.chapters.where(_isBack).length;
    if (gone.isEmpty && back == 0) return const SizedBox.shrink();
    final l10n = context.l10n;
    final tokens = context.shiori;
    Widget icon(IconData icon) =>
        Icon(icon, size: tokens.scaled(20), color: tokens.color.fgMuted);
    return Semantics(
      button: back == 0,
      child: InkWell(
        onTap: back == 0 ? () => _show(context, manga, gone) : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.density.minTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
            child: Row(
              spacing: ShioriSpace.s8,
              children: [
                icon(
                  back == 0
                      ? Symbols.playlist_remove_rounded
                      : Symbols.check_rounded,
                ),
                Expanded(
                  child: Text(
                    back == 0
                        ? l10n.chapters_not_at_source(
                            countOfChapters(l10n, manga.itemType, gone.length),
                            manga.source ?? '',
                          )
                        : chaptersBack(l10n, manga, back),
                    style: tokens.text.meta.copyWith(color: tokens.color.fg),
                  ),
                ),
                if (back == 0) icon(Symbols.chevron_right_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _show(BuildContext page, Manga manga, List<Chapter> gone) =>
    showShioriSheet<void>(
      page,
      title: page.l10n.not_at_source(manga.source ?? ''),
      scrollable: false,
      builder: (_) => _Unlisted(manga: manga, gone: gone, page: page),
    );

class _Unlisted extends StatefulWidget {
  const _Unlisted({
    required this.manga,
    required this.gone,
    required this.page,
  });

  final Manga manga;
  final List<Chapter> gone;
  final BuildContext page;

  @override
  State<_Unlisted> createState() => _UnlistedState();
}

class _UnlistedState extends State<_Unlisted> {
  late final _downloaded = downloadRepository.getDownloadedIdsAmong([
    for (final c in widget.gone) c.id!,
  ]);

  final _picked = <int, bool>{};

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final Manga(:itemType, :chapters) = widget.manga;
    final source = widget.manga.source ?? '';
    bool isDownloaded(Chapter c) => _downloaded.contains(c.id);
    bool isBookmarked(Chapter c) => c.isBookmarked ?? false;
    bool hasNotes(Chapter c) => (c.annotations ?? '').isNotEmpty;
    bool goes(Chapter c) =>
        _picked[c.id] ?? !(isDownloaded(c) || isBookmarked(c) || hasNotes(c));
    final going = widget.gone.where(goes).toList();
    final most = widget.gone.length * 2 > chapters.length;

    final change = ShioriButton(
      variant: most
          ? ShioriButtonVariant.primary
          : ShioriButtonVariant.secondary,
      label: l10n.change_source,
      icon: Symbols.swap_horiz_rounded,
      expand: true,
      onPressed: () {
        Navigator.pop(context);
        changeSourceOf(widget.page, widget.manga);
      },
    );
    final remove = ShioriButton(
      variant: most
          ? ShioriButtonVariant.secondary
          : ShioriButtonVariant.primary,
      label: going.isEmpty
          ? l10n.remove
          : l10n.remove_chapters(countOfChapters(l10n, itemType, going.length)),
      expand: true,
      onPressed: going.isEmpty
          ? null
          : () {
              Navigator.pop(context);
              removeChaptersWithUndo(widget.manga, going);
            },
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ShioriSpace.s16,
            0,
            ShioriSpace.s16,
            ShioriSpace.s8,
          ),
          child: Text(
            most ? l10n.source_dropped_most(source) : l10n.not_at_source_info,
            style: tokens.text.body.copyWith(color: tokens.color.fgMuted),
          ),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: widget.gone.length,
            itemBuilder: (_, i) {
              final c = widget.gone[i];
              return CheckboxListTile(
                value: goes(c),
                title: Text(nameOfChapter(c, widget.manga, l10n)),
                subtitle: Text(
                  [
                    c.isRead ?? false ? l10n.read_count : l10n.unread,
                    if (isDownloaded(c)) l10n.downloaded,
                    if (isBookmarked(c)) l10n.bookmarked,
                    if (hasNotes(c)) l10n.book_highlights,
                  ].join(' · '),
                ),
                onChanged: (on) => setState(() => _picked[c.id!] = on!),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.all(ShioriSpace.s16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: ShioriSpace.s8,
            children: most ? [change, remove] : [remove, change],
          ),
        ),
      ],
    );
  }
}
