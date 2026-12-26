import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/extension_update.dart';

final installedSourcesProvider = StreamProvider<List<Source>>(
  (ref) => sourceRepository.watchInstalled(),
);

bool hasInstalledSource(List<Source> sources, Manga manga) => sources.any(
  (s) =>
      s.itemType == manga.itemType &&
      (manga.sourceId != null && s.id == manga.sourceId ||
          s.name?.toLowerCase() == manga.source?.toLowerCase() &&
              s.lang == manga.lang),
);

final extensionUpdateCountProvider = Provider.family<int, ItemType>((
  ref,
  itemType,
) {
  final showNsfw = ref.watch(showNSFWStateProvider);
  final sources = ref.watch(installedSourcesProvider).value ?? const <Source>[];
  return sources
      .where(
        (s) =>
            s.itemType == itemType &&
            (showNsfw || !(s.isNsfw ?? false)) &&
            hasUpdate(s),
      )
      .length;
});
