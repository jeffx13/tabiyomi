import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/modules/title/mark_read_offer.dart';
import 'package:mangayomi/modules/title/providers/isar_providers.dart';
import 'package:mangayomi/modules/widgets/notice_line.dart';
import 'package:mangayomi/modules/widgets/tracker_logo.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/tracker_sync.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

const _lookAgainAfter = Duration(minutes: 10);

final _lookedAt = <int, DateTime>{};

final _listedProvider = StreamProvider.autoDispose.family<List<Track>, int>((
  ref,
  mangaId,
) {
  unawaited(_look(ref.container, mangaId));
  return trackRepository
      .watchByMangaId(mangaId)
      .map((links) => links.where(_isListed).toList());
});

bool _isListed(Track link) =>
    link.onList && link.syncId != TrackerProviders.local.syncId;

Future<void> _look(ProviderContainer container, int mangaId) async {
  final last = _lookedAt[mangaId];
  final now = DateTime.now();
  if (last != null && now.difference(last) < _lookAgainAfter) return;
  _lookedAt[mangaId] = now;
  final signedIn = {
    for (final account in trackRepository.getAllPreferences()) account.syncId,
  };
  final links = trackRepository
      .getAllByMangaId(mangaId)
      .where((link) => _isListed(link) && signedIn.contains(link.syncId));
  final sync = container.read(trackerSyncProvider.notifier);
  for (final ofTracker in links.groupListsBy((link) => link.syncId).values) {
    final itemType = ofTracker.first.itemType;
    try {
      itemType == ItemType.anime
          ? await sync.lookAll(ofTracker)
          : await sync.look(ofTracker.first, itemType);
    } catch (_) {
      _lookedAt.remove(mangaId);
    }
  }
}

class CatchUpLine extends ConsumerStatefulWidget {
  const CatchUpLine({super.key, required this.manga});

  final Manga manga;

  @override
  ConsumerState<CatchUpLine> createState() => _CatchUpLineState();
}

class _CatchUpLineState extends ConsumerState<CatchUpLine> {
  List<Object?>? _asOf;
  (Track, CatchUp)? _found;

  (Track, CatchUp)? _furthest(List<Track> links) {
    final id = widget.manga.id;
    final asOf = [
      for (final link in links) ...[
        link.id,
        link.lastChapterRead,
        link.declinedAt,
      ],
      chapterRepository.countedByMangaId(id),
      chapterRepository.countReadByMangaId(id),
    ];
    if (!listEquals(asOf, _asOf)) {
      _asOf = asOf;
      _found = [
        for (final link in links)
          if ((link.lastChapterRead ?? 0) > (link.declinedAt ?? 0))
            if (catchUpWith(widget.manga, link) case final ahead?)
              (link, ahead),
      ].sortedBy<num>((found) => found.$2.listed).lastOrNull;
    }
    return _found;
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.manga.id!;
    ref.watch(chapterChangesProvider(mangaId: id));
    final links = ref.watch(_listedProvider(id)).value;
    final found = links == null ? null : _furthest(links);
    return AnimatedSize(
      duration: ShioriMotion.of(context, ShioriMotion.standard),
      alignment: Alignment.topCenter,
      child: found == null
          ? const SizedBox(width: double.infinity)
          : _line(context, found.$1, found.$2),
    );
  }

  Widget _line(BuildContext context, Track link, CatchUp ahead) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    return NoticeLine(
      said: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s8),
          child: TrackerLogo.round(syncId: link.syncId!, size: 20),
        ),
        Text(
          l10n.tracker_is_at(trackerName(l10n, link.syncId!), ahead.at),
          style: tokens.text.meta.copyWith(color: tokens.color.fg),
        ),
        ShioriButton.quiet(
          label: ahead.label(l10n, widget.manga.itemType),
          onPressed: () => ahead.mark(
            ProviderScope.containerOf(context, listen: false),
            widget.manga,
          ),
        ),
      ],
      actions: [
        IconButton(
          tooltip: l10n.dismiss,
          icon: Icon(
            Symbols.close_rounded,
            size: tokens.scaled(20),
            color: tokens.color.fgMuted,
          ),
          onPressed: () => trackRepository.declineCatchingUp([
            for (final link in trackRepository.getAllByMangaId(widget.manga.id))
              link.id!,
          ]),
        ),
      ],
    );
  }
}
