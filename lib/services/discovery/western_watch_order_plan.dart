import 'package:mangayomi/services/discovery/search_target.dart';
import 'package:mangayomi/services/discovery/trakt_models.dart';

enum WesternWatchOrderItemKind { movie, show, season, episode }

enum WesternWatchOrderItemRole { previous, current, next, neutral }

enum WesternWatchOrderSourceKind { publicList, showSeasons }

final class WesternWatchOrderSource {
  const WesternWatchOrderSource({
    required this.kind,
    required this.name,
    this.author,
    this.isOfficial = false,
  });

  final WesternWatchOrderSourceKind kind;
  final String name;
  final String? author;
  final bool isOfficial;
}

final class WesternWatchOrderOption {
  const WesternWatchOrderOption({
    required this.key,
    required this.name,
    required this.isOfficial,
    this.author,
  });

  factory WesternWatchOrderOption.fromCandidate(TraktListCandidate candidate) {
    return WesternWatchOrderOption(
      key: candidate.stableKey,
      name: candidate.name,
      author: candidate.author,
      isOfficial: candidate.isOfficial,
    );
  }

  final String key;
  final String name;
  final String? author;
  final bool isOfficial;
}

final class WesternWatchOrderItem {
  const WesternWatchOrderItem({
    required this.key,
    required this.title,
    required this.kind,
    required this.depth,
    required this.role,
    required this.searchTarget,
    required this.ids,
    this.image,
    this.year,
    this.seasonNumber,
    this.episodeNumber,
    this.episodeCount,
  });

  final String key;
  final String title;
  final WesternWatchOrderItemKind kind;

  final int depth;
  final WesternWatchOrderItemRole role;
  final SearchTarget searchTarget;
  final TraktIds ids;
  final String? image;

  final int? year;
  final int? seasonNumber;
  final int? episodeNumber;
  final int? episodeCount;

  WesternWatchOrderItem withRole(WesternWatchOrderItemRole value) {
    return WesternWatchOrderItem(
      key: key,
      title: title,
      kind: kind,
      depth: depth,
      role: value,
      searchTarget: searchTarget,
      ids: ids,
      image: image,
      year: year,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
      episodeCount: episodeCount,
    );
  }
}

final class WesternWatchOrderPlan {
  const WesternWatchOrderPlan({
    required this.source,
    required this.items,
    required this.options,
    this.selectedCandidateKey,
    this.cut = false,
  });

  final bool cut;
  final WesternWatchOrderSource source;
  final List<WesternWatchOrderItem> items;

  final List<WesternWatchOrderOption> options;
  final String? selectedCandidateKey;
}
