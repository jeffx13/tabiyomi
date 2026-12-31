import 'package:mangayomi/modules/activity/activity_cover.dart';
import 'package:mangayomi/modules/updates/widgets/update_menu.dart';
import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/updates/widgets/update_chapter_list_tile_widget.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/modules/widgets/locked_row.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/modules/widgets/tv_row_button.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

class SeriesDayUpdates {
  SeriesDayUpdates({
    required this.mangaId,
    required this.day,
    required this.updates,
  });

  final int mangaId;

  final String day;

  final List<Update> updates;

  String get latest => updates.first.date ?? '';
}

List<SeriesDayUpdates> groupUpdatesBySeries(
  List<Update> updates, {
  required int? Function(Update) mangaIdOf,
  required String Function(Update) dayOf,
}) {
  final groups = <(int, String), List<Update>>{};
  for (final u in updates) {
    final mangaId = mangaIdOf(u);
    if (mangaId == null) continue;
    (groups[(mangaId, dayOf(u))] ??= []).add(u);
  }
  int when(Update u) => int.tryParse(u.date ?? '') ?? 0;
  int newestFirst(Update a, Update b) {
    final byDate = when(b).compareTo(when(a));
    return byDate != 0 ? byDate : (b.id ?? 0).compareTo(a.id ?? 0);
  }

  return [
    for (final MapEntry(key: (mangaId, day), value: list) in groups.entries)
      SeriesDayUpdates(
        mangaId: mangaId,
        day: day,
        updates: list..sort(newestFirst),
      ),
  ];
}

List<Chapter> inReadingOrder(Manga manga, Iterable<Chapter> chapters) {
  final places = {
    for (final (i, c) in manga.chaptersInOrder().indexed) c.id: i,
  };
  return chapters.sortedBy<num>((c) => places[c.id] ?? places.length);
}

class SeriesUpdatesTile extends ConsumerStatefulWidget {
  const SeriesUpdatesTile({
    super.key,
    required this.manga,
    required this.chapters,
    required this.opens,
    this.isNew = false,
    this.namesKind = false,
    this.picks,
  });

  final Manga manga;

  final List<Chapter> chapters;

  final Chapter opens;

  final bool isNew;

  final bool namesKind;

  final UpdatePicks? picks;

  @override
  ConsumerState<SeriesUpdatesTile> createState() => _SeriesUpdatesTileState();
}

class _SeriesUpdatesTileState extends ConsumerState<SeriesUpdatesTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final material = MaterialLocalizations.of(context);
    final manga = widget.manga;
    final chapters = widget.chapters;
    final opens = widget.opens;
    final kind = manga.itemType;
    final unread = chapters.where((c) => !(c.isRead ?? false)).length;
    final locked = ref.watchLockOf(opens);
    void read() => pushMangaReaderView(
      context: context,
      chapter: opens..manga.value = manga,
    );
    final open = [
      for (final c in chapters)
        if (ref.watchLockOf(c) == null) c,
    ];
    final picks = widget.picks;
    final picking = picks?.on ?? false;
    final ids = [for (final c in open) c.id!];
    final picked = picking && ids.isNotEmpty && picks!.picked.containsAll(ids);
    final pick = ids.isEmpty ? null : () => picks?.toggle(ids);
    ShioriListRow row({
      VoidCallback? onTap,
      VoidCallback? onHold,
      VoidCallback? onCover,
    }) => ShioriListRow(
      leading: ActivityCover(
        manga,
        small: true,
        chosen: picked,
        onTap: onCover,
      ),
      title: manga.name!,
      titleMaxLines: 2,
      subtitleIcon: widget.namesKind ? kind.symbol : null,
      subtitle: [
        if (widget.namesKind) kind.localized(l10n),
        if (unread == 0)
          countOfChapters(l10n, kind, chapters.length)
        else if (widget.isNew)
          l10n.n_new(unread)
        else if (kind == ItemType.anime)
          l10n.n_unwatched(unread)
        else
          l10n.n_unread(unread),
        if (!(opens.isRead ?? false))
          l10n.next_named(nameOfChapter(opens, manga, l10n))
        else
          nameOfChapter(chapters.first, manga, l10n),
        if (locked != null) lockInWords(l10n, locked),
      ].join(' · '),
      dimmed: unread == 0 || locked != null,
      selected: picked,
      onTap: onTap,
      onLongPress: onHold,
      onSecondaryTap: onHold,
    );
    final arrow = Semantics(
      expanded: _open,
      child: IconButton(
        tooltip: _open
            ? material.expandedIconTapHint
            : material.collapsedIconTapHint,
        onPressed: () => setState(() => _open = !_open),
        icon: AnimatedRotation(
          turns: _open ? 0.5 : 0,
          duration: ShioriMotion.of(context, ShioriMotion.fast),
          child: const Icon(Symbols.expand_more_rounded),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isTv)
          TvListRow(
            children: [
              Expanded(
                child: TvRowButton(
                  onTap: locked == null ? read : () {},
                  onLongPress: open.isEmpty
                      ? null
                      : () => showUpdateMenu(context, manga, open),
                  child: row(),
                ),
              ),
              arrow,
            ],
          )
        else
          ColoredBox(
            color: picked ? context.shiori.color.chosen : Colors.transparent,
            child: Row(
              children: [
                Expanded(
                  child: row(
                    onTap: picking
                        ? pick
                        : locked == null
                        ? read
                        : null,
                    onHold: pick,
                    onCover: picking
                        ? null
                        : () => context.push(
                            '/manga-reader/detail',
                            extra: manga.id,
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: ShioriSpace.s8,
                  ),
                  child: arrow,
                ),
              ],
            ),
          ),
        AnimatedSize(
          duration: ShioriMotion.of(context, ShioriMotion.standard),
          curve: ShioriMotion.standardCurve,
          alignment: Alignment.topCenter,
          child: _open
              ? Column(
                  children: [
                    for (final chapter in inReadingOrder(manga, chapters))
                      UpdateChapterListTileWidget(
                        chapter: chapter,
                        manga: manga,
                        underTitle: true,
                        picks: picks,
                      ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}
