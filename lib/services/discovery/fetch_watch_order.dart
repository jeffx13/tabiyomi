import 'dart:convert';

import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/discovery/anilist_discovery.dart';
import 'package:mangayomi/services/discovery/discovery_media.dart';
import 'package:mangayomi/services/discovery/media_catalog_resolver.dart';
import 'package:mangayomi/services/discovery/media_lookup_context.dart';
import 'package:mangayomi/services/discovery/related_titles.dart';
import 'package:mangayomi/services/discovery/search_target.dart';
import 'package:mangayomi/services/discovery/service_availability.dart';
import 'package:mangayomi/services/discovery/watch_order_plan.dart';
import 'package:mangayomi/services/discovery/western_watch_order.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/log/logger.dart';

const _sequelData =
    "&types%5B%5D=1&types%5B%5D=3&types%5B%5D=2&types%5B%5D=4&types%5B%5D=9&score=0&date_from=false&date_to=false&include_ptw=1&exclude_h=1&exclude_planned=1&exclude_dropped=0&exclude_not_aired=0&exclude_short=1&exclude_short_value=3";

Track? sequelTrack(List<Track> tracks) {
  const lists = [TrackerProviders.myAnimeList, TrackerProviders.anilist];
  if (!lists.any(
    (t) => trackRepository.findPreferenceBySyncId(t.syncId) != null,
  )) {
    return null;
  }
  return [
    for (final list in lists)
      ...tracks.where((t) => t.syncId == list.syncId && (t.mediaId ?? 0) > 0),
  ].firstOrNull;
}

Future<WatchOrderPlan> withListedSequels(
  WatchOrderPlan plan,
  Track track,
) async {
  if (plan.items.any((item) => item.role == WatchOrderRole.next)) return plan;
  final List<SequelItem> sequels;
  try {
    sequels = await fetchSequelsOf(track);
  } catch (error) {
    AppLogger.log('[sequels] $error', logLevel: LogLevel.warning);
    return plan.copyWith(partial: true);
  }
  final held = {for (final item in plan.items) ...item.ids};
  final added = <WatchOrderItem>[];
  for (final sequel in sequels) {
    final ids = <CatalogId>[
      if (int.tryParse(sequel.id) case final mal?)
        (TrackerProviders.myAnimeList.syncId, mal),
      if (int.tryParse(sequel.anilistId ?? '') case final anilist?)
        (TrackerProviders.anilist.syncId, anilist),
    ];
    if (ids.any(held.contains)) continue;
    added.add(
      WatchOrderItem(
        key: 'sequel:${sequel.id}',
        image: sequel.image,
        name: sequel.title,
        nameEnglish: null,
        format: sequel.type.toUpperCase(),
        episodeCount: int.tryParse(sequel.episodes),
        searchTarget: SearchTarget(
          query: sequel.title,
          itemType: ItemType.anime,
        ),
        role: WatchOrderRole.next,
        ids: ids,
      ),
    );
  }
  return plan.copyWith(items: [...plan.items, ...added]);
}

Future<List<SequelItem>> fetchSequelsOf(Track track) async {
  final mediaId = track.mediaId;
  if (mediaId == null || mediaId <= 0) return const [];
  Future<TrackPreference?> account(TrackerProviders tracker) =>
      trackRepository.findPreferenceBySyncIdAsync(tracker.syncId);
  final mal = await account(TrackerProviders.myAnimeList);
  final anilist = await account(TrackerProviders.anilist);
  final fromAnilist = track.syncId == TrackerProviders.anilist.syncId;
  final malId = fromAnilist ? await fetchMalId(mediaId) : mediaId;
  if (malId == null) return const [];
  final data = await fetchSequels(
    fromAnilist && anilist?.displayName != null ? null : mal?.username,
    anilist?.displayName,
  );
  return [
    for (final sequel in data)
      if (sequel.reason.any((r) => r.id == '$malId')) sequel,
  ];
}

Future<List<SequelItem>> fetchSequels(
  String? malUsername,
  String? anilistUsername,
) async {
  if (malUsername == null && anilistUsername == null) {
    return [];
  }
  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
  final res = await http.post(
    Uri.parse("https://chiaki.site/?/tools/sequel_locator_fetch"),
    headers: {
      "content-type": "application/x-www-form-urlencoded; charset=UTF-8",
      "priority": "u=1, i",
      "Referer": "https://chiaki.site/?/tools/watch_order",
      "User-Agent": metadataApiUserAgent,
    },
    body:
        "user=${malUsername ?? anilistUsername}&list_source=${malUsername != null ? "mal" : "anilist"}$_sequelData",
  );
  if (res.statusCode != 200) {
    throw Exception('chiaki.site: HTTP ${res.statusCode}');
  }
  final data = (jsonDecode(res.body) as Map<String, dynamic>)["data"];
  if (data is! List) throw Exception('chiaki.site: unexpected answer');
  return [for (final e in data) SequelItem.fromJson(e)];
}

Future<WatchOrderPlan> fetchWatchOrder(
  String id, {
  DiscoveryService source = DiscoveryService.anilist,
  ItemType itemType = ItemType.anime,
}) async {
  final rootId = int.tryParse(id);
  final provenance = WatchOrderSource(
    kind: WatchOrderSourceKind.animeReleaseOrder,
    service: source.label,
  );
  if (rootId == null) {
    return WatchOrderPlan(source: provenance, items: const []);
  }

  const chain = {"PREQUEL", "SEQUEL", "PARENT"};
  const extra = {
    "SIDE_STORY",
    "SPIN_OFF",
    "ALTERNATIVE",
    "SUMMARY",
    "COMPILATION",
  };
  final collected = <int, DiscoveryMedia>{};
  var partial = false;
  final queue = <int>[rootId];
  final visited = <int>{};
  var queries = 0;
  while (queue.isNotEmpty && queries < 20) {
    final current = queue.removeAt(0);
    if (!visited.add(current)) continue;
    queries++;
    final DiscoveryMedia? self;
    final List<DiscoveryRelation> relations;
    try {
      (self, relations) = await fetchMediaWithRelations(
        current,
        source: source,
        itemType: itemType,
      );
    } on Exception {
      if (collected.isEmpty) rethrow;
      partial = true;
      break;
    }
    if (self != null && relatedItemType(self) == itemType) {
      collected[self.id] = self;
    }
    for (final r in relations) {
      if (relatedItemType(r.media) != itemType) continue;
      if (chain.contains(r.relationType)) {
        collected[r.media.id] = r.media;
        if (!visited.contains(r.media.id)) queue.add(r.media.id);
      } else if (extra.contains(r.relationType)) {
        collected[r.media.id] = r.media;
      }
    }
  }

  if (!visited.containsAll(queue)) partial = true;

  final unique = collected.values.toList()
    ..sort((a, b) => a.startSortKey.compareTo(b.startSortKey));

  final currentIndex = unique.indexWhere((m) => m.id == rootId);
  final items = <WatchOrderItem>[];
  for (var i = 0; i < unique.length; i++) {
    final m = unique[i];
    final role = currentIndex < 0
        ? WatchOrderRole.next
        : i < currentIndex
        ? WatchOrderRole.previous
        : i == currentIndex
        ? WatchOrderRole.current
        : WatchOrderRole.next;
    items.add(
      WatchOrderItem(
        key: '${m.source.name}:${m.id}',
        image: m.coverImage ?? "",
        name: m.romaji ?? m.title,
        nameEnglish: m.english,
        nameNative: m.native,
        format: m.format,
        year: m.startYear,
        month: m.startMonth,
        episodeCount: itemType == ItemType.anime ? m.episodes : m.chapters,
        searchTarget: SearchTarget(
          query: m.english ?? m.romaji ?? m.native ?? m.title,
          itemType: itemType,
        ),
        role: role,
        ids: m.catalogIds,
      ),
    );
  }
  return WatchOrderPlan(
    source: provenance,
    items: List.unmodifiable(items),
    partial: partial,
  );
}

Future<WatchOrderPlan> fetchWatchOrderByName(
  String name, {
  ItemType itemType = ItemType.anime,
}) async {
  final ref = await searchMediaRef(itemType, name);
  if (ref == null) {
    return const WatchOrderPlan(
      source: WatchOrderSource(
        kind: WatchOrderSourceKind.animeReleaseOrder,
        service: 'AniList',
      ),
      items: [],
    );
  }
  final (source, mediaId) = ref;
  return fetchWatchOrder(
    mediaId.toString(),
    source: source,
    itemType: itemType,
  );
}

Future<WatchOrderPlan?> fetchWatchOrderForMedia(
  MediaLookupContext media, {
  String? selectedSourceKey,
  WesternWatchOrderPlanner? planner,
  MediaCatalogResolver? catalogResolver,
}) async {
  final resolved = await (catalogResolver ?? MediaCatalogResolver()).resolve(
    media,
  );
  if (resolved.catalog == DiscoveryCatalog.anilist) {
    final id = resolved.anilistId;
    return id == null
        ? fetchWatchOrderByName(media.title, itemType: media.itemType)
        : fetchWatchOrder(id.toString(), itemType: media.itemType);
  }
  return (planner ?? WesternWatchOrderPlanner()).build(
    media,
    selectedOptionKey: selectedSourceKey,
    resolvedRoot: resolved.traktRoot,
  );
}

class SequelItem {
  final String id;
  final String? anilistId;
  final String image;
  final String episodes;
  final String title;
  final String type;
  final List<SequelReason> reason;

  SequelItem({
    required this.id,
    required this.anilistId,
    required this.image,
    required this.episodes,
    required this.title,
    required this.type,
    required this.reason,
  });

  factory SequelItem.fromJson(Map<String, dynamic> json) {
    return SequelItem(
      id: json["id"],
      anilistId: json["anilist_id"],
      image: "https://chiaki.site/${json["image_url"]}",
      episodes: json["episodes"],
      title: json["title"],
      type: json["type"],
      reason:
          (json["reason"] as List?)
              ?.map((e) => SequelReason.fromJson(e))
              .toList() ??
          [],
    );
  }
}

class SequelReason {
  final String id;

  SequelReason({required this.id});

  factory SequelReason.fromJson(Map<String, dynamic> json) =>
      SequelReason(id: json["id"]);
}
