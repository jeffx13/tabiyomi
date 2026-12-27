import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/services/discovery/search_target.dart';
import 'package:mangayomi/services/discovery/trakt_models.dart';
import 'package:mangayomi/services/discovery/watch_order_plan.dart';

List<WatchOrderItem> rootCenteredRows(List<WatchOrderItem> rows, int max) {
  final groups = <List<WatchOrderItem>>[];
  for (final row in rows) {
    if (row.depth == 0) {
      groups.add([row]);
    } else if (groups.isNotEmpty) {
      groups.last.add(row);
    }
  }
  final currentGroup = groups.indexWhere(
    (group) => group.first.role == WatchOrderRole.current,
  );
  if (currentGroup == -1 || groups.isEmpty) return const [];

  final groupCount = groups.length < max ? groups.length : max;
  var start = currentGroup - (groupCount ~/ 2);
  if (start < 0) start = 0;
  if (start + groupCount > groups.length) {
    start = groups.length - groupCount;
  }
  final selected = groups.sublist(start, start + groupCount);
  final retained = <int, List<WatchOrderItem>>{
    for (var index = 0; index < selected.length; index++)
      index: [selected[index].first],
  };
  var remaining = max - selected.length;
  final localCurrent = currentGroup - start;
  final allocationOrder = List.generate(selected.length, (index) => index)
    ..sort((a, b) {
      final byDistance = (a - localCurrent).abs().compareTo(
        (b - localCurrent).abs(),
      );
      return byDistance == 0 ? a.compareTo(b) : byDistance;
    });
  for (final index in allocationOrder) {
    if (remaining <= 0) break;
    final children = selected[index].skip(1).take(remaining);
    retained[index]!.addAll(children);
    remaining -= retained[index]!.length - 1;
  }
  return List.unmodifiable([
    for (var index = 0; index < selected.length; index++) ...retained[index]!,
  ]);
}

List<WatchOrderItem> seasonRows(
  List<TraktSeason> seasons, {
  required ItemType itemType,
  required String anchorKey,
}) {
  final ordered = seasons.where((season) => season.number != 0).toList()
    ..sort((a, b) => a.number.compareTo(b.number));
  return List.unmodifiable([
    for (final season in ordered)
      WatchOrderItem(
        key: '$anchorKey:season:${season.number}',
        name: season.title ?? '',
        depth: 1,
        searchTarget: SearchTarget(
          query: season.show.title,
          itemType: itemType,
        ),
        image: season.show.posterUrl ?? '',
        year: season.firstAired?.year,
        seasonNumber: season.number,
        episodeCount: season.episodeCount,
      ),
  ]);
}

WatchOrderItem titleRow(
  TraktRootMedia media,
  ItemType itemType, {
  String? keySuffix,
}) {
  return WatchOrderItem(
    key: keySuffix == null ? media.stableKey : '${media.stableKey}:$keySuffix',
    name: media.title,
    searchTarget: SearchTarget(query: media.title, itemType: itemType),
    ids: [
      if (media.ids.trakt case final trakt?)
        (TrackerProviders.trakt.syncId, trakt),
    ],
    image: media.posterUrl ?? '',
    year: media.year,
  );
}

WatchOrderItem explicitSeasonRow(
  TraktListItem item, {
  required TraktRootMedia parent,
  required ItemType itemType,
}) {
  final number = item.seasonNumber!;
  return WatchOrderItem(
    key: '${parent.stableKey}:season:$number:${item.ids.trakt ?? item.rank}',
    name: item.title,
    depth: 1,
    searchTarget: SearchTarget(query: parent.title, itemType: itemType),
    image: parent.posterUrl ?? '',
    year: item.year,
    seasonNumber: number,
  );
}

WatchOrderItem syntheticSeasonRow(
  TraktRootMedia parent,
  int seasonNumber, {
  required ItemType itemType,
  String? keySuffix,
}) {
  return WatchOrderItem(
    key:
        '${parent.stableKey}:season:$seasonNumber:group${keySuffix == null ? '' : ':$keySuffix'}',
    name: '',
    depth: 1,
    searchTarget: SearchTarget(query: parent.title, itemType: itemType),
    image: parent.posterUrl ?? '',
    seasonNumber: seasonNumber,
  );
}

WatchOrderItem episodeRow(
  TraktListItem item, {
  required TraktRootMedia parent,
  required ItemType itemType,
}) {
  return WatchOrderItem(
    key:
        '${parent.stableKey}:season:${item.seasonNumber}:episode:${item.episodeNumber}:${item.ids.trakt ?? item.rank}',
    name: item.title,
    depth: 2,
    searchTarget: SearchTarget(query: parent.title, itemType: itemType),
    image: parent.posterUrl ?? '',
    year: item.year,
    seasonNumber: item.seasonNumber,
    episodeNumber: item.episodeNumber,
  );
}

List<WatchOrderItem> assignTopLevelRoles(
  List<WatchOrderItem> rows,
  Set<String> ofRoot,
) {
  bool isRoot(WatchOrderItem row) => ofRoot.contains(row.key);
  var currentIndex = rows.indexWhere(
    (row) => isRoot(row) && !row.key.contains(':group:'),
  );
  if (currentIndex == -1) currentIndex = rows.indexWhere(isRoot);
  if (currentIndex == -1) return List.unmodifiable(rows);

  return List.unmodifiable([
    for (final (index, row) in rows.indexed)
      row.withRole(
        index == currentIndex
            ? WatchOrderRole.current
            : row.depth != 0 || isRoot(row)
            ? WatchOrderRole.neutral
            : index < currentIndex
            ? WatchOrderRole.previous
            : WatchOrderRole.next,
      ),
  ]);
}

bool isSameTitle(TraktRootMedia a, TraktRootMedia b) {
  final (first, second) = (a.ids, b.ids);
  return a.type == b.type &&
      ((first.trakt != null && first.trakt == second.trakt) ||
          (first.tmdb != null && first.tmdb == second.tmdb) ||
          (first.tvdb != null && first.tvdb == second.tvdb) ||
          (first.imdb != null && first.imdb == second.imdb) ||
          (first.slug != null && first.slug == second.slug));
}
