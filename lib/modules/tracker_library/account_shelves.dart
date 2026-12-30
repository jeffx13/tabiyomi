import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/modules/tracker_library/tracker_shelf.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/tracker_sync.dart';
import 'package:mangayomi/repositories/tracker_library_cache_repository.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';
import 'package:mangayomi/services/trackers/simkl.dart';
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
  final doing = [
    account.own(anime ? TrackStatus.watching : TrackStatus.reading),
    account.own(anime ? TrackStatus.planToWatch : TrackStatus.planToRead),
  ];
  final done = [
    account.own(TrackStatus.completed),
    account.own(TrackStatus.onHold),
    account.own(TrackStatus.dropped),
  ];
  final films = account.own(
    TrackStatus.planToWatch,
    title: l10n.shelf_watchlist_movies,
    films: true,
  );
  final public = account.public;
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
    ...doing,
    ...switch (tracker) {
      TrackerProviders.anilist => [
        if (anime)
          public(l10n.shelf_airing, 'status: RELEASING, sort: POPULARITY_DESC'),
        public(l10n.shelf_trending, 'sort: TRENDING_DESC'),
        public(l10n.popular, 'sort: POPULARITY_DESC'),
        public(
          l10n.shelf_upcoming,
          'status: NOT_YET_RELEASED, sort: [POPULARITY_DESC, TRENDING_DESC]',
        ),
        if (!anime)
          public(
            l10n.latest,
            'sort: [UPDATED_AT_DESC, POPULARITY_DESC], status: RELEASING',
          ),
      ],
      TrackerProviders.myAnimeList => switch (itemType) {
        ItemType.anime => [
          public(l10n.shelf_airing, 'airing'),
          public(l10n.popular, 'bypopularity'),
          public(l10n.shelf_upcoming, 'upcoming'),
        ],
        ItemType.manga => [
          public(l10n.popular, 'bypopularity'),
          public(l10n.shelf_top_manga, 'manga'),
          public(l10n.shelf_top_manhwa, 'manhwa'),
          public(l10n.shelf_top_manhua, 'manhua'),
        ],
        ItemType.novel => [public(l10n.shelf_best_rated, 'novels')],
      },
      TrackerProviders.kitsu => [
        public(l10n.popular, 'popularityRank'),
        public(l10n.latest, '-updatedAt'),
        public(l10n.shelf_best_rated, '-averageRating'),
      ],
      TrackerProviders.simkl => [
        films,
        public(l10n.shelf_airing, 'airing?date=today&sort=rank'),
        public(l10n.shelf_trending, simklTrending),
        public(l10n.shelf_trending_movies, simklTrending, films: true),
        public(l10n.shelf_all_time, 'best/all?type=tv'),
      ],
      TrackerProviders.trakt => [
        films,
        public(l10n.shelf_trending, 'trending'),
        public(l10n.shelf_trending_movies, 'trending', films: true),
        public(l10n.popular, 'popular'),
        public(l10n.shelf_popular_movies, 'popular', films: true),
        public(l10n.shelf_all_time, 'favorited/all'),
        public(l10n.shelf_top_movies, 'favorited/all', films: true),
      ],
      TrackerProviders.local => [
        ...done,
        account.own(anime ? TrackStatus.reWatching : TrackStatus.reReading),
      ],
      TrackerProviders.bangumi => [
        ...done,
        public(l10n.shelf_best_rated, 'rank'),
      ],
    },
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

  TrackerShelf public(String title, String by, {bool films = false}) =>
      TrackerShelf(
        key: '$_syncId-${_kind(films)}-$by',
        title: title,
        syncId: _syncId,
        itemType: _itemType,
        maxAge: publicShelfAge,
        load: () {
          final tracker = asked(films: films);
          return tracker.ranked(by, tracker.isManga);
        },
      );

  String _kind(bool films) => films ? 'film' : _itemType.name;
}

Future<void> renewAccount(ProviderContainer container, int syncId) =>
    container.read(trackersProvider).of(syncId).checkRefresh();
