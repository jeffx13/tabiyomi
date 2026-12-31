import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/updates/providers/updates_last_seen_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/providers/show_updates_badge_state_provider.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

final removedUpdatesProvider = NotifierProvider<RemovedUpdates, Set<int>>(
  RemovedUpdates.new,
);

class RemovedUpdates extends Notifier<Set<int>> {
  @override
  Set<int> build() => const {};

  void add(Iterable<int> ids) => state = {...state, ...ids};

  void remove(Set<int> ids) => state = state.difference(ids);
}

final _found = StreamProvider.autoDispose<List<Update>>((ref) {
  final hidden = ref.watch(hideItemsStateProvider);
  final seen = ref.watch(updatesLastSeenStateProvider);
  ref.watch(updatesRuleProvider);
  return updateRepository
      .watchUnreadExcludingHiddenItemTypes(
        hideManga: hidden.contains('/MangaLibrary'),
        hideAnime: hidden.contains('/AnimeLibrary'),
        hideNovel: hidden.contains('/NovelLibrary'),
        since: seen,
      )
      .asyncMap(listedUpdatesInPassing);
});

final newUpdatesProvider = Provider.autoDispose<Map<ItemType, int>>((ref) {
  final removed = ref.watch(removedUpdatesProvider);
  final titles = [
    for (final update in ref.watch(_found).value ?? const <Update>[])
      if (!removed.contains(update.id)) ?update.mangaId,
  ];
  final kinds = {
    for (final manga
        in mangaRepository.getAllByIds(titles.toSet().toList()).nonNulls)
      manga.id: manga.itemType,
  };
  final counts = <ItemType, int>{};
  for (final title in titles) {
    if (kinds[title] case final kind?) counts[kind] = (counts[kind] ?? 0) + 1;
  }
  return counts;
});

final updateBadgesProvider = Provider.autoDispose<Map<ItemType, int>>((ref) {
  final news = ref.watch(newUpdatesProvider);
  return ref.watch(showUpdatesBadgeStateProvider) ? news : const {};
});

final updatesBadgeProvider = Provider.autoDispose<int>(
  (ref) => ref.watch(updateBadgesProvider).values.sum,
);
