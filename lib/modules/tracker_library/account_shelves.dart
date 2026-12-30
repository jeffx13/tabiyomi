import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/modules/tracker_library/tracker_shelf.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/tracker_sync.dart';
import 'package:mangayomi/repositories/tracker_library_cache_repository.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';
import 'package:mangayomi/utils/status_names.dart';

List<TrackerShelf> accountShelves(
  BuildContext context, {
  required TrackerProviders tracker,
  required ItemType itemType,
  String query = '',
}) {
  final l10n = context.l10n;
  final account = _Account(context, tracker, itemType);
  final anime = itemType == ItemType.anime;
  return [
    if (query.isNotEmpty)
      TrackerShelf(
        key: '${tracker.syncId}-search-${itemType.name}-$query',
        title: l10n.shelf_search_results,
        syncId: tracker.syncId,
        itemType: itemType,
        load: () {
          final tracker = account.asked();
          return tracker.search(query, tracker.isManga);
        },
      ),
    account.own(anime ? TrackStatus.watching : TrackStatus.reading),
    account.own(anime ? TrackStatus.planToWatch : TrackStatus.planToRead),
    if (tracker == TrackerProviders.simkl || tracker == TrackerProviders.trakt)
      account.own(
        TrackStatus.planToWatch,
        title: l10n.shelf_watchlist_movies,
        films: true,
      ),
    if (tracker == TrackerProviders.bangumi ||
        tracker == TrackerProviders.local) ...[
      account.own(TrackStatus.completed),
      account.own(TrackStatus.onHold),
      account.own(TrackStatus.dropped),
    ],
    if (tracker == TrackerProviders.local)
      account.own(anime ? TrackStatus.reWatching : TrackStatus.reReading),
  ];
}

class _Account {
  _Account(this._context, this._tracker, this._itemType)
    : _container = ProviderScope.containerOf(_context, listen: false);

  final BuildContext _context;
  final TrackerProviders _tracker;
  final ItemType _itemType;

  final ProviderContainer _container;

  int get _syncId => _tracker.syncId;

  // Simkl and Trakt take films under the manga type
  BaseTracker asked({bool films = false}) => _container
      .read(trackersProvider)
      .of(_syncId, films ? ItemType.manga : _itemType);

  TrackerShelf own(TrackStatus status, {String? title, bool films = false}) =>
      TrackerShelf(
        key: '${ownListsOf(_syncId)}${_kind(films)}-${status.name}',
        title: title ?? getTrackStatus(status, _context),
        syncId: _syncId,
        itemType: _itemType,
        status: status,
        maxAge: _tracker == TrackerProviders.local
            ? null
            : const Duration(minutes: 10),
        cover: (entry) => asked(films: films).coverOf(entry),
        load: () {
          final tracker = asked(films: films);
          return tracker.listed(status, tracker.isManga);
        },
      );

  String _kind(bool films) => films ? 'film' : _itemType.name;
}

Future<void> renewAccount(ProviderContainer container, int syncId) =>
    container.read(trackersProvider).of(syncId).checkRefresh();
