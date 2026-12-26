import 'package:collection/collection.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/services/discovery/anilist_discovery.dart';
import 'package:mangayomi/services/discovery/discovery_media.dart';
import 'package:mangayomi/services/discovery/kitsu_discovery.dart';
import 'package:mangayomi/services/discovery/media_lookup_context.dart';
import 'package:mangayomi/services/discovery/search_target.dart';
import 'package:mangayomi/services/discovery/service_availability.dart';
import 'package:mangayomi/services/discovery/show_search.dart';
import 'package:mangayomi/services/releases/airing_store.dart';
import 'package:mangayomi/services/trackers/seasons.dart';

class RelatedTitle {
  const RelatedTitle({
    required this.title,
    required this.relation,
    required this.itemType,
    this.coverImage,
    this.format,
    this.names = const TitleNames(),
    this.ids = const [],
  });

  final String title;

  final String relation;

  final ItemType itemType;

  final String? coverImage;

  final String? format;

  final TitleNames names;

  final List<CatalogId> ids;

  bool crossesMedium(ItemType from) => _isVideo(itemType) != _isVideo(from);
}

bool _isVideo(ItemType type) => type == ItemType.anime;

ItemType relatedItemType(DiscoveryMedia media) {
  if ((media.type ?? '').toUpperCase() == 'ANIME') return ItemType.anime;
  final format = (media.format ?? '').toUpperCase();
  if (format == 'NOVEL' || format == 'LIGHT_NOVEL') return ItemType.novel;
  return ItemType.manga;
}

List<RelatedTitle> orderRelations(
  List<DiscoveryRelation> relations,
  ItemType from,
) {
  final out = <RelatedTitle>[];
  final seen = <String>{};

  for (final relation in relations) {
    final media = relation.media;
    final title = media.english ?? media.romaji ?? media.native;
    if (title == null || title.isEmpty) continue;

    final itemType = relatedItemType(media);
    if (!seen.add('${itemType.name}:${title.toLowerCase()}')) continue;

    out.add(
      RelatedTitle(
        title: title,
        relation: relation.relationType.toUpperCase(),
        itemType: itemType,
        coverImage: media.coverImage,
        format: media.format,
        names: TitleNames(english: media.english, native: media.native),
        ids: media.catalogIds,
      ),
    );
  }

  out.sort((a, b) => _rank(a, from).compareTo(_rank(b, from)));
  return out;
}

int _rank(RelatedTitle title, ItemType from) {
  if (title.relation == 'ADAPTATION') return title.crossesMedium(from) ? 0 : 1;
  return switch (title.relation) {
    'SEQUEL' => 2,
    'PREQUEL' => 3,
    'PARENT' => 4,
    'SIDE_STORY' => 5,
    'SPIN_OFF' => 6,
    'ALTERNATIVE' || 'ALTERNATIVE_SETTING' || 'ALTERNATIVE_VERSION' => 7,
    _ => 8,
  };
}

Future<MediaLookupContext> subjectOf(Manga manga, List<Track> tracks) async {
  final seasons = TitleSeasons.of(manga);
  final season = seasons.listed.elementAtOrNull(seasons.placeNow);
  final media = MediaLookupContext.fromManga(
    manga,
    tracks: tracks,
    anilistId: season?.aniListId,
  );
  if (media.catalog != DiscoveryCatalog.anilist || media.anilistId != null) {
    return media;
  }
  final mal =
      season?.malId ??
      tracks.firstWhereOrNull((track) => track.syncId == 1)?.mediaId ??
      manga.idsOnTrackers[1];
  final known = airingStore.peek(manga)?.show;
  if (known != null && (mal == null || mal == known.malId)) {
    return media.on(known.id, known.title);
  }
  try {
    final found = mal != null
        ? await fetchMedia(mal, onMal: media.itemType)
        : media.itemType == ItemType.anime
        ? await findShow(media.title)
        : null;
    return found == null ? media : media.on(found.id, found.title);
  } on Exception {
    return media;
  }
}

Future<List<RelatedTitle>> fetchRelatedTitles(MediaLookupContext media) async {
  if (media.anilistId case final id?) {
    try {
      final (_, relations) = await fetchMediaWithRelations(
        id,
        itemType: media.itemType,
      );
      return orderRelations(relations, media.itemType);
    } on DiscoveryUnavailable catch (_) {}
  }
  final kind = media.itemType == ItemType.anime
      ? ItemType.anime
      : ItemType.manga;
  final mediaId = await kitsuSearchMediaId(kind, media.title);
  if (mediaId == null) return const [];
  final (_, relations) = await kitsuMediaWithRelations(kind, mediaId);
  return orderRelations(relations, media.itemType);
}
