import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/modules/tracker_library/tracker_shelf.dart';
import 'package:mangayomi/services/discovery/anilist_discovery.dart';
import 'package:mangayomi/services/discovery/discovery_media.dart';
import 'package:mangayomi/services/discovery/mangaupdates_discovery.dart';
import 'package:mangayomi/services/discovery/trakt_discovery.dart';
import 'package:mangayomi/services/trackers/anilist_values.dart';

List<TrackerShelf> discoverShelves(
  AppLocalizations l10n, {
  required ItemType itemType,
  required bool adult,
  required FutureOr<void> Function(BuildContext context, TrackSearch entry)
  onTap,
}) {
  final anime = itemType == ItemType.anime;
  TrackerShelf shelf(
    String title,
    String list,
    int syncId,
    Future<List<DiscoveryMedia>> Function() fetch,
  ) => TrackerShelf(
    key: 'discover-${itemType.name}-$list-$adult',
    title: title,
    syncId: syncId,
    itemType: itemType,
    maxAge: publicShelfAge,
    onTap: onTap,
    load: () async => [
      for (final media in await fetch())
        TrackSearch(
          syncId: syncId,
          mediaId: media.id,
          title: media.searchTitle,
          coverUrl: media.coverImage ?? '',
          totalChapter: anime ? media.episodes : media.chapters,
          score: anilistAverageOutOfTen(media.averageScore),
          summary: media.description ?? '',
          startDate: '${media.startYear ?? ''}',
          genres: media.genres,
          trackingUrl: '',
        ),
    ],
  );
  return [
    for (final (list, title) in [
      (DiscoverShelf.trending, l10n.shelf_trending),
      (DiscoverShelf.popular, l10n.popular),
      if (itemType != ItemType.novel) ...[
        (DiscoverShelf.thisSeason, l10n.shelf_this_season),
        (DiscoverShelf.upcoming, l10n.shelf_upcoming),
      ],
    ])
      shelf(
        title,
        list.name,
        TrackerProviders.anilist.syncId,
        () => fetchDiscoverShelf(itemType, list, adult: adult),
      ),
    if (itemType == ItemType.novel)
      for (final (list, title) in [
        (NovelShelf.bestRated, l10n.shelf_best_rated),
        (NovelShelf.mostRead, l10n.shelf_most_read),
      ])
        shelf(
          title,
          list.name,
          mangaUpdatesSyncId,
          () => fetchNovelShelf(list, adult: adult),
        ),
    if (anime)
      for (final (list, films, title) in [
        ('trending', false, l10n.shelf_trending_series),
        ('popular', false, l10n.shelf_popular_series),
        ('trending', true, l10n.shelf_trending_movies),
        ('popular', true, l10n.shelf_popular_movies),
      ])
        TrackerShelf(
          key: 'discover-${films ? 'film' : 'series'}-$list',
          title: title,
          syncId: TrackerProviders.trakt.syncId,
          itemType: itemType,
          maxAge: publicShelfAge,
          onTap: onTap,
          load: () => TraktDiscovery().shelf(list, films: films),
        ),
  ];
}
