import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/updates/providers/updates_last_seen_provider.dart';
import 'package:mangayomi/providers/installed_sources_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/show_updates_badge_state_provider.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/utils/item_type_filters.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:shiori/shiori.dart';

Widget _counted(int count, Widget icon) => count == 0
    ? icon
    : MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Badge(label: Text('$count'), child: icon),
      );

class ExtensionBadgeWidget extends ConsumerWidget {
  const ExtensionBadgeWidget({super.key, required this.icon});

  final Widget icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var count = 0;
    for (final type in visibleItemTypes(ref.watch(hideItemsStateProvider))) {
      count += ref.watch(extensionUpdateCountProvider(type));
    }
    return _counted(count, icon);
  }
}

final _newUpdates = StreamProvider.autoDispose<int>((ref) {
  final hideItems = ref.watch(hideItemsStateProvider);
  final lastSeenAt = ref.watch(updatesLastSeenStateProvider);
  ref.watch(updatesRuleProvider);
  return updateRepository
      .watchUnreadExcludingHiddenItemTypes(
        hideManga: hideItems.contains("/MangaLibrary"),
        hideAnime: hideItems.contains("/AnimeLibrary"),
        hideNovel: hideItems.contains("/NovelLibrary"),
        since: lastSeenAt,
      )
      .asyncMap(listedUpdatesInPassing)
      .map((updates) => countNewUpdates(updates, lastSeenAt));
});

class UpdatesBadgeWidget extends ConsumerWidget {
  const UpdatesBadgeWidget({super.key, required this.icon});

  final Widget icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showUpdatesBadgeStateProvider)) return icon;
    return _counted(ref.watch(_newUpdates).value ?? 0, icon);
  }
}

final _failedDownloads = StreamProvider.autoDispose<int>(
  (_) => downloadRepository.watchFailed(),
);

class FailedDownloadsDot extends ConsumerWidget {
  const FailedDownloadsDot({super.key, required this.icon});

  final Widget icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = ref.watch(_failedDownloads).value ?? 0;
    return failed == 0
        ? icon
        : Semantics(
            label: context.l10n.n_failed(failed),
            child: Badge(smallSize: ShioriSpace.s8, child: icon),
          );
  }
}
