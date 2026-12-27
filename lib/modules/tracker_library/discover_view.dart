import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/tracker_library/discover_shelves.dart';
import 'package:mangayomi/modules/tracker_library/tracker_shelves.dart';
import 'package:mangayomi/modules/widgets/about_title_sheet.dart';
import 'package:mangayomi/modules/widgets/refresh_action.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/discovery/anilist_discovery.dart';
import 'package:mangayomi/services/discovery/discovery_media.dart';
import 'package:mangayomi/services/discovery/mangaupdates_discovery.dart';
import 'package:mangayomi/services/discovery/recommendation.dart';
import 'package:mangayomi/services/discovery/search_target.dart';
import 'package:mangayomi/services/title_score.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  final _shelves = GlobalKey<TrackerShelvesState>();

  @override
  Widget build(BuildContext context) {
    final kinds = ref.watch(visibleKindsProvider);
    final kind = ref.watch(currentKindProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.discover),
        actions: [
          RefreshAction(
            onRefresh: () async => _shelves.currentState?.refresh(),
          ),
        ],
      ),
      body: Column(
        children: [
          if (kinds.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ShioriSpace.s16,
                vertical: ShioriSpace.s4,
              ),
              child: ShioriSegmentedControl<ItemType>(
                segments: [
                  for (final kind in kinds)
                    ShioriSegment(
                      value: kind,
                      label: kind.localized(context.l10n),
                    ),
                ],
                selected: kind,
                onSelected: ref.read(currentKindProvider.notifier).set,
              ),
            ),
          Expanded(
            child: DiscoverView(itemType: kind, shelves: _shelves),
          ),
        ],
      ),
    );
  }
}

class DiscoverView extends ConsumerWidget {
  const DiscoverView({super.key, required this.itemType, this.shelves});

  final ItemType itemType;

  final GlobalKey<TrackerShelvesState>? shelves;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TrackerShelves(
    key: shelves,
    shelves: discoverShelves(
      context.l10n,
      itemType: itemType,
      adult: ref.watch(showNSFWStateProvider),
      onTap: _find,
    ),
  );

  Future<void> _find(BuildContext context, TrackSearch entry) async {
    if (entry.syncId == mangaUpdatesSyncId) return _findNovel(context, entry);
    final score = entry.score ?? 0;
    final search = await showAboutTitleSheet(
      context,
      title: entry.title ?? '',
      cover: entry.coverUrl,
      facts: (
        year: null,
        rating: score <= 0 ? null : starScore(score),
        genres: const [],
        description: null,
      ),
      more: () => _factsOf(entry.mediaId),
    );
    if (search && context.mounted) {
      await context.push('/findTracked', extra: (entry, itemType));
    }
  }

  Future<void> _findNovel(BuildContext context, TrackSearch entry) async {
    Future<DiscoveryMedia>? asked;
    final score = entry.score ?? 0;
    final rating = score <= 0 ? null : starScore(score);
    final search = await showAboutTitleSheet(
      context,
      title: entry.title ?? '',
      cover: entry.coverUrl,
      facts: (
        year: int.tryParse(entry.startDate ?? ''),
        rating: rating,
        genres: entry.genres ?? const [],
        description: entry.summary,
      ),
      more: () => (asked = fetchNovel(entry.mediaId!)).then<TitleFacts?>(
        (media) => (
          year: media.startYear,
          rating: rating,
          genres: media.genres,
          description: media.description,
        ),
      ),
    );
    if (search && context.mounted) {
      final names = asked!.then(
        (media) => TitleNames(english: media.english, native: media.native),
      )..ignore();
      await context.push(
        '/findTitle',
        extra: (
          SearchTarget(query: entry.title ?? '', itemType: ItemType.novel),
          TitleNames(later: names),
        ),
      );
    }
  }

  Future<TitleFacts?> _factsOf(int? id) async {
    if (id == null) return null;
    final media = await fetchMedia(id);
    return media == null
        ? null
        : titleFactsOf(
            RecommendationResult.fromDiscovery(media, itemType: itemType),
          );
  }
}
