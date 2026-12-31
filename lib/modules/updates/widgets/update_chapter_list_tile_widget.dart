import 'package:mangayomi/modules/activity/activity_cover.dart';
import 'package:mangayomi/modules/updates/widgets/update_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/modules/downloads/download_page_widget.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/installed_sources_provider.dart';
import 'package:mangayomi/modules/widgets/locked_row.dart';
import 'package:mangayomi/modules/widgets/tv_row_button.dart';
import 'package:shiori/shiori.dart';

class UpdatePicks {
  UpdatePicks(this.picked, this.toggle);

  final Set<int> picked;
  final void Function(Iterable<int> ids) toggle;

  bool get on => picked.isNotEmpty;
}

class UpdateChapterListTileWidget extends ConsumerWidget {
  final Chapter chapter;
  final Manga manga;

  final Chapter? opens;

  final bool underTitle;

  final bool namesKind;

  final UpdatePicks? picks;

  const UpdateChapterListTileWidget({
    required this.chapter,
    required this.manga,
    this.opens,
    this.underTitle = false,
    this.namesKind = false,
    this.picks,
    super.key,
  });

  Chapter get _target => opens ?? chapter;

  void _read(BuildContext context) => pushMangaReaderView(
    context: context,
    chapter: _target..manga.value = manga,
  );

  ShioriListRow _row(
    BuildContext context,
    WidgetRef ref, {
    VoidCallback? onTap,
    VoidCallback? onHold,
    bool openDetail = false,
    bool picked = false,
    ChapterLock? locked,
    Widget? trailing,
  }) {
    final l10n = context.l10n;
    final lock = locked == null ? null : lockInWords(l10n, locked);
    final name = nameOfChapter(chapter, manga, l10n);
    if (underTitle) {
      return ShioriListRow(
        leading: SizedBox(
          width: ActivityCover.heightIn(context) * coverAspect,
          child: picked
              ? Icon(
                  Symbols.check_circle_rounded,
                  fill: 1,
                  color: context.shiori.color.accentInk,
                )
              : null,
        ),
        title: name,
        titleMaxLines: 2,
        subtitle: lock ?? chapter.scanlator,
        dimmed: lock != null || (chapter.isRead ?? false),
        selected: picked,
        onTap: onTap,
        onLongPress: onHold,
        onSecondaryTap: onHold,
        trailing: trailing,
      );
    }
    return ShioriListRow(
      leading: ActivityCover(
        manga,
        small: true,
        chosen: picked,
        onTap: openDetail
            ? () => context.push('/manga-reader/detail', extra: manga.id)
            : null,
      ),
      title: manga.name!,
      titleMaxLines: 2,
      subtitleIcon: namesKind ? manga.itemType.symbol : null,
      subtitle: [
        if (namesKind) manga.itemType.localized(l10n),
        name,
        if (_target.id != chapter.id && !(_target.isRead ?? false))
          l10n.next_named(nameOfChapter(_target, manga, l10n)),
        ?lock,
      ].join(' · '),
      dimmed: lock != null || (chapter.isRead ?? false),
      selected: picked,
      onTap: onTap,
      onLongPress: onHold,
      onSecondaryTap: onHold,
      trailing: trailing,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(installedSourcesProvider).asData?.value;
    final hasDownload = showsDownload(
      ref,
      chapter,
      canFetch: sources != null && hasInstalledSource(sources, manga),
    );
    final locked = ref.watchLockOf(_target);
    final mark = ref.watchLockOf(chapter) != null;
    if (isTv) {
      return TvListRow(
        children: [
          Expanded(
            child: TvRowButton(
              onTap: locked == null ? () => _read(context) : () {},
              onLongPress: mark
                  ? null
                  : () => showUpdateMenu(context, manga, [chapter]),
              child: _row(context, ref, locked: locked),
            ),
          ),
          if (mark)
            const LockMark()
          else if (hasDownload)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s8),
              child: ChapterPageDownload(chapter: chapter),
            ),
        ],
      );
    }
    final picks = this.picks;
    final picking = picks?.on ?? false;
    final picked = picks?.picked.contains(chapter.id) ?? false;
    final pick = mark ? null : () => picks?.toggle([chapter.id!]);
    return _row(
      context,
      ref,
      openDetail: !picking,
      picked: picked,
      locked: locked,
      onTap: picking
          ? pick
          : locked == null
          ? () => _read(context)
          : null,
      onHold: pick,
      trailing: mark
          ? const LockMark()
          : hasDownload && !picking
          ? ChapterPageDownload(chapter: chapter)
          : null,
    );
  }
}
