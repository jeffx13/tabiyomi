import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/main_view/providers/tv_mode_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

abstract final class NavGroup {
  static const library = '_library';
  static const activity = '_activity';

  static const members = {
    library: ['/MangaLibrary', '/AnimeLibrary', '/NovelLibrary'],
    activity: ['/updates', '/history', '/upcoming'],
  };

  static String? of(String? route) {
    if (route == null) return null;
    for (final MapEntry(:key, :value) in members.entries) {
      if (value.contains(route)) return key;
    }
    return null;
  }
}

String libraryRouteFor(ItemType type) => switch (type) {
  ItemType.manga => '/MangaLibrary',
  ItemType.anime => '/AnimeLibrary',
  ItemType.novel => '/NovelLibrary',
};

List<String> groupDestinations(List<String> destinations) {
  final counts = <String, int>{};
  for (final d in destinations) {
    final g = NavGroup.of(d);
    if (g != null) counts[g] = (counts[g] ?? 0) + 1;
  }
  final out = <String>[];
  for (final d in destinations) {
    final g = NavGroup.of(d);
    if (g == null || g == NavGroup.library && counts[g]! < 2) {
      out.add(d);
    } else if (!out.contains(g)) {
      out.add(g);
    }
  }
  return out;
}

String resolveNavDestination(
  String destination, {
  required List<String> visible,
  String? lastVisited,
}) {
  final members = NavGroup.members[destination];
  if (members == null) return destination;
  if (lastVisited != null &&
      (visible.contains(lastVisited) ||
          lastVisited == '/upcoming' && visible.any(members.contains))) {
    return lastVisited;
  }
  return visible.firstWhere(members.contains, orElse: () => members.first);
}

String? destinationOf(
  String route,
  List<String> shown, {
  Iterable<String> hidden = const [],
}) {
  if (hidden.contains(route)) return null;
  final group = NavGroup.of(route);
  if (group != null && shown.contains(group)) return group;
  if (shown.contains(route)) return route;
  if (route != '/upcoming') return null;
  return shown.where(NavGroup.members[NavGroup.activity]!.contains).firstOrNull;
}

final visibleNavDestinationsProvider = Provider<List<String>>((ref) {
  final order = ref.watch(navigationOrderStateProvider);
  final hidden = ref.watch(hideItemsStateProvider);
  final animeOnly = ref.watch(animeOnlyTvModeProvider);
  return order
      .where((d) => !hidden.contains(d))
      .where(
        (d) => !animeOnly || (d != '/MangaLibrary' && d != '/NovelLibrary'),
      )
      .toList();
});

class LastNavMemberState extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => const {};

  void visit(String route) {
    final group = NavGroup.of(route);
    if (group == null || state[group] == route) return;
    state = {...state, group: route};
  }
}

final lastNavMemberProvider =
    NotifierProvider<LastNavMemberState, Map<String, String>>(
      LastNavMemberState.new,
    );
