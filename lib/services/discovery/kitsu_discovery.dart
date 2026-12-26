import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/discovery/discovery_media.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/services/discovery/service_availability.dart';
import 'package:mangayomi/utils/constant.dart';

const String _kitsuEndpoint = "https://kitsu.app/api/edge";
const Duration _kitsuTimeout = Duration(seconds: 15);

String _kitsuType(ItemType itemType) =>
    itemType == ItemType.anime ? "anime" : "manga";

Future<Map<String, dynamic>?> _get(
  String path,
  Map<String, String> query,
) async {
  final known = ServiceAvailability.outage(DiscoveryService.kitsu);
  if (known != null) throw known;

  final client = http.Client();
  try {
    final res = await client
        .get(
          Uri.parse('$_kitsuEndpoint$path').replace(queryParameters: query),
          headers: const {
            "Accept": "application/vnd.api+json",
            "User-Agent": metadataApiUserAgent,
          },
        )
        .timeout(_kitsuTimeout);

    if (res.statusCode == 429) {
      final wait = int.tryParse(res.headers['retry-after'] ?? '') ?? 30;
      throw ServiceAvailability.markDown(
        DiscoveryService.kitsu,
        "is rate limiting requests (HTTP 429)",
        cooldown: Duration(seconds: wait.clamp(5, 120)),
      );
    }
    if (res.statusCode == 403 || res.statusCode >= 500) {
      throw ServiceAvailability.markDown(
        DiscoveryService.kitsu,
        "answered HTTP ${res.statusCode}",
      );
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) return null;
    ServiceAvailability.markUp(DiscoveryService.kitsu);
    return decoded;
  } on TimeoutException {
    throw ServiceAvailability.markDown(
      DiscoveryService.kitsu,
      "did not answer within ${_kitsuTimeout.inSeconds}s",
      cooldown: const Duration(minutes: 2),
    );
  } on DiscoveryUnavailable {
    rethrow;
  } on Exception catch (e) {
    if (isNetworkFailure(e)) {
      throw DiscoveryUnavailable(DiscoveryService.kitsu, "network failure\n$e");
    }
    throw ServiceAvailability.markDown(
      DiscoveryService.kitsu,
      "answered something unreadable\n$e",
      cooldown: const Duration(minutes: 2),
    );
  } finally {
    client.close();
  }
}

DiscoveryMedia kitsuMediaFrom(Map<String, dynamic> entry) {
  final rawId = entry["id"];
  final id = int.tryParse('$rawId');
  if (id == null) throw FormatException("Invalid Kitsu media ID: $rawId");
  final attributes = (entry["attributes"] as Map<String, dynamic>?) ?? const {};
  final titles = (attributes["titles"] as Map<String, dynamic>?) ?? const {};
  final poster = attributes["posterImage"] as Map<String, dynamic>?;
  final rating = double.tryParse('${attributes["averageRating"] ?? ''}');
  final startDate = '${attributes["startDate"] ?? ''}'.split('-');

  return DiscoveryMedia(
    id: id,
    source: DiscoveryService.kitsu,
    romaji:
        titles["en_jp"] as String? ?? attributes["canonicalTitle"] as String?,
    english: titles["en"] as String?,
    native: titles["ja_jp"] as String?,
    coverImage: poster?["large"] as String? ?? poster?["original"] as String?,
    description: attributes["synopsis"] as String?,
    format: (attributes["subtype"] as String?)?.toUpperCase(),
    status: (attributes["status"] as String?)?.toUpperCase(),
    episodes: attributes["episodeCount"] as int?,
    chapters: attributes["chapterCount"] as int?,
    averageScore: rating?.round(),
    type: entry["type"] == "anime" ? "ANIME" : "MANGA",
    startYear: startDate.isNotEmpty ? int.tryParse(startDate.first) : null,
    startMonth: startDate.length > 1 ? int.tryParse(startDate[1]) : null,
  );
}

Future<int?> kitsuSearchMediaId(ItemType itemType, String title) async {
  final body = await _get('/${_kitsuType(itemType)}', {
    'filter[text]': title,
    'page[limit]': '5',
  });
  final data = (body?["data"] as List?)
      ?.whereType<Map<String, dynamic>>()
      .toList();
  if (data == null || data.isEmpty) return null;

  final best = bestTitleMatch(title, [for (final e in data) kitsuTitlesOf(e)]);
  if (best == null) return null;
  return int.tryParse('${data[best]["id"]}');
}

List<String> kitsuTitlesOf(Map<String, dynamic> entry) {
  final attributes = (entry["attributes"] as Map<String, dynamic>?) ?? const {};
  final titles = (attributes["titles"] as Map<String, dynamic>?) ?? const {};
  return [
    ...titles.values.whereType<String>(),
    if (attributes["canonicalTitle"] case final String canonical) canonical,
    ...?(attributes["abbreviatedTitles"] as List?)?.whereType<String>(),
  ].where((t) => t.isNotEmpty).toList();
}

Future<(DiscoveryMedia?, List<DiscoveryRelation>)> kitsuMediaWithRelations(
  ItemType itemType,
  int mediaId,
) async {
  final self = await _get('/${_kitsuType(itemType)}/$mediaId', const {});
  final selfData = self?["data"] as Map<String, dynamic>?;
  final media = selfData == null ? null : kitsuMediaFrom(selfData);

  final body = await _get('/media-relationships', {
    'filter[source_id]': '$mediaId',
    'filter[source_type]': itemType == ItemType.anime ? 'Anime' : 'Manga',
    'include': 'destination',
    'page[limit]': '20',
  });

  return (media, kitsuRelationsFrom(body));
}

const _relationNames = {'spinoff': 'SPIN_OFF', 'parent_story': 'PARENT'};

List<DiscoveryRelation> kitsuRelationsFrom(Map<String, dynamic>? body) {
  final data = body?["data"] as List?;
  final included = body?["included"] as List?;
  if (data == null || included == null) return const [];

  final byId = <String, Map<String, dynamic>>{};
  for (final entry in included.whereType<Map<String, dynamic>>()) {
    byId['${entry["type"]}:${entry["id"]}'] = entry;
  }

  final relations = <DiscoveryRelation>[];
  for (final entry in data.whereType<Map<String, dynamic>>()) {
    final destination =
        ((entry["relationships"] as Map<String, dynamic>?)?["destination"]
                as Map<String, dynamic>?)?["data"]
            as Map<String, dynamic>?;
    if (destination == null) continue;
    final media = byId['${destination["type"]}:${destination["id"]}'];
    if (media == null) continue;
    final role =
        (entry["attributes"] as Map<String, dynamic>?)?["role"] as String?;
    relations.add(
      DiscoveryRelation(
        relationType: _relationNames[role] ?? (role ?? '').toUpperCase(),
        media: kitsuMediaFrom(media),
      ),
    );
  }
  return relations;
}
