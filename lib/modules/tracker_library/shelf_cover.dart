import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/modules/title/widgets/tracker_facts.dart';
import 'package:mangayomi/modules/tracker_library/tracker_item_card.dart';
import 'package:mangayomi/modules/tracker_library/tracker_shelf.dart';
import 'package:mangayomi/modules/widgets/cover_view_widget.dart';
import 'package:mangayomi/modules/widgets/entry_badge_chip.dart';
import 'package:mangayomi/modules/widgets/in_library_badge.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/library_titles_provider.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ShelfCover extends ConsumerWidget {
  const ShelfCover({
    super.key,
    required this.contents,
    required this.entry,
    required this.width,
  });

  final ShelfContents contents;
  final TrackSearch entry;
  final double width;

  TrackerShelf get _shelf => contents.shelf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    unawaited(contents.findCover(entry));
    final l10n = context.l10n;
    final library = ref.watch(libraryTitlesProvider);
    final link = _shelf.onDevice
        ? null
        : library.linkTo(_shelf.itemType, (_shelf.syncId, entry.mediaId ?? 0));
    final held = _shelf.onDevice
        ? entry.mediaId
        : link?.mangaId ??
              library.find(
                _shelf.itemType,
                names: [entry.title, entry.originalTitle, ...entry.names],
              );
    final manga = held == null ? null : mangaRepository.findById(held);
    final read =
        link != null &&
            (link.updatedAt ?? 0) > contents.came!.millisecondsSinceEpoch
        ? link.lastChapterRead ?? 0
        : entry.lastChapterRead ?? 0;
    final fresh = !_followed || _isOver(manga)
        ? 0
        : link != null
        ? library.unreadPast(link, read)
        : math.max(0, (entry.aired ?? 0) - read);
    final words = _words(l10n, read);
    final marked = held != null && !_shelf.onDevice;
    void about() => showTrackerItemSheet(
      context,
      track: entry,
      itemType: _shelf.itemType,
      mangaId: held,
    );
    return MergeSemantics(
      child: Semantics(
        value: [
          ?words,
          if (fresh > 0) l10n.n_new(fresh),
          if (marked) l10n.in_library,
        ].join(', '),
        child: CoverTile(
          width: width,
          image: _shelf.onDevice && manga != null
              ? resolveCoverImage(manga, ref)
              : (entry.coverUrl ?? '').isEmpty
              ? null
              : coverProvider(entry.coverUrl!),
          title: entry.title ?? '',
          subtitle: words,
          over: ExcludeSemantics(
            child: _marks(context, inLibrary: marked, fresh: fresh),
          ),
          onTap: held != null
              ? () => context.push('/manga-reader/detail', extra: held)
              : _shelf.onTap == null
              ? about
              : () => _shelf.onTap!(context, entry),
          onLongPress: _shelf.onDevice || _shelf.onTap != null ? null : about,
        ),
      ),
    );
  }

  Widget _marks(
    BuildContext context, {
    required bool inLibrary,
    required int fresh,
  }) {
    final public = _shelf.status == null;
    return Stack(
      children: [
        if (inLibrary && public)
          const Positioned.fill(child: ColoredBox(color: inLibraryVeil)),
        Positioned(
          top: ShioriSpace.s4,
          left: ShioriSpace.s4,
          right: ShioriSpace.s4,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (inLibrary && public)
                const Flexible(child: InLibraryBadge())
              else if (inLibrary)
                EntryBadgeChip(
                  label: context.l10n.in_library,
                  icon: Symbols.book_2_rounded,
                )
              else
                const SizedBox.shrink(),
              if (fresh > 0)
                EntryBadgeChip(
                  label: context.l10n.n_new(fresh),
                  tone: EntryBadgeChip.accent(context),
                ),
            ],
          ),
        ),
      ],
    );
  }

  bool get _followed => const {
    TrackStatus.reading,
    TrackStatus.watching,
    TrackStatus.reReading,
    TrackStatus.reWatching,
  }.contains(_shelf.status);

  bool _isOver(Manga? manga) =>
      entry.isOver ??
      const {
        Status.completed,
        Status.publishingFinished,
        Status.canceled,
      }.contains(manga?.status);

  String? _words(AppLocalizations l10n, int read) {
    final score = entry.scoreLabel;
    final rating = score == null ? null : '★ $score';
    switch (_shelf.status) {
      case null:
        return rating;
      case TrackStatus.planToRead ||
          TrackStatus.planToWatch ||
          TrackStatus.completed:
        return entry.length(l10n, _shelf.itemType) ?? rating;
      default:
        final all = entry.totalChapter ?? 0;
        return all > 0
            ? l10n.done_of_total('$read', '$all')
            : read == 0
            ? l10n.not_started
            : _shelf.itemType == ItemType.anime
            ? l10n.watch_order_episode(read)
            : l10n.chapter_numbered(read);
    }
  }
}
