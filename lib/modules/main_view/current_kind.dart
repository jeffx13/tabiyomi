import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/main_view/nav_actions.dart';
import 'package:mangayomi/modules/main_view/nav_groups.dart';
import 'package:mangayomi/router/router.dart';

final visibleKindsProvider = Provider<List<ItemType>>(
  (ref) => [
    for (final route in ref.watch(visibleNavDestinationsProvider))
      ?itemTypeForNavDest(route),
  ],
);

final currentKindProvider = NotifierProvider<CurrentKind, ItemType>(
  CurrentKind.new,
);

class CurrentKind extends Notifier<ItemType> {
  ItemType? _picked;

  @override
  ItemType build() {
    ref.listen(routerCurrentLocationStateProvider, (_, location) {
      if (itemTypeForNavDest(location ?? '') case final kind?) set(kind);
    });
    final visible = ref.watch(visibleKindsProvider);
    if (visible.contains(_picked)) return _picked!;
    return visible.firstOrNull ?? ItemType.manga;
  }

  void set(ItemType kind) {
    state = _picked = kind;
    ref.read(lastNavMemberProvider.notifier).visit(libraryRouteFor(kind));
  }
}

final activityKindProvider = NotifierProvider<ActivityKind, ItemType>(
  ActivityKind.new,
);

class ActivityKind extends Notifier<ItemType> {
  @override
  ItemType build() => ref.watch(currentKindProvider);

  void turn(ItemType kind) => state = kind;

  void pick(ItemType kind) {
    ref.read(currentKindProvider.notifier).set(kind);
    state = kind;
  }
}
