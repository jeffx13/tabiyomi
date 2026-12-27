import 'package:mangayomi/services/discovery/search_target.dart';

enum WatchOrderSourceKind {
  animeReleaseOrder,
  traktOfficialList,
  traktCommunityList,
  traktSeasons,
}

class WatchOrderSource {
  const WatchOrderSource({
    required this.kind,
    required this.service,
    this.name,
    this.author,
  });

  final WatchOrderSourceKind kind;
  final String service;
  final String? name;
  final String? author;
}

class WatchOrderOption {
  const WatchOrderOption({
    required this.key,
    required this.name,
    required this.isOfficial,
    this.author,
  });

  final String key;
  final String name;
  final bool isOfficial;
  final String? author;
}

class WatchOrderPlan {
  const WatchOrderPlan({
    required this.source,
    required this.items,
    this.options = const [],
    this.selectedOptionKey,
    this.partial = false,
  });

  final bool partial;

  final WatchOrderSource source;
  final List<WatchOrderItem> items;
  final List<WatchOrderOption> options;
  final String? selectedOptionKey;

  WatchOrderPlan copyWith({List<WatchOrderItem>? items, bool? partial}) =>
      WatchOrderPlan(
        source: source,
        items: items ?? this.items,
        options: options,
        selectedOptionKey: selectedOptionKey,
        partial: partial ?? this.partial,
      );
}

enum WatchOrderRole { previous, current, next, neutral }

class WatchOrderItem {
  const WatchOrderItem({
    required this.key,
    required this.image,
    required this.name,
    required this.searchTarget,
    this.nameEnglish,
    this.depth = 0,
    this.role = WatchOrderRole.neutral,
    this.format,
    this.year,
    this.seasonNumber,
    this.episodeNumber,
    this.episodeCount,
    this.nameNative,
    this.month,
    this.ids = const [],
  });

  final String key;
  final String image;
  final String name;
  final String? nameEnglish;
  final SearchTarget? searchTarget;

  final int depth;
  final WatchOrderRole role;
  final String? format;
  final int? year;
  final int? seasonNumber;
  final int? episodeNumber;

  final int? episodeCount;
  final String? nameNative;
  final int? month;

  final List<CatalogId> ids;

  WatchOrderItem withRole(WatchOrderRole role) => WatchOrderItem(
    key: key,
    image: image,
    name: name,
    nameEnglish: nameEnglish,
    searchTarget: searchTarget,
    depth: depth,
    role: role,
    format: format,
    year: year,
    seasonNumber: seasonNumber,
    episodeNumber: episodeNumber,
    episodeCount: episodeCount,
    nameNative: nameNative,
    month: month,
    ids: ids,
  );
}
