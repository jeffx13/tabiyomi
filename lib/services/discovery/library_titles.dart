import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/discovery/search_target.dart';
import 'package:mangayomi/services/discovery/title_match.dart';

class LibraryTitles {
  final _byName = <ItemType, Map<ShowKey, int>>{};

  int? find(
    ItemType itemType, {
    Iterable<CatalogId> ids = const [],
    Iterable<String?> names = const [],
  }) {
    final byName = _byName.putIfAbsent(itemType, () => _read(itemType));
    for (final (syncId, mediaId) in ids) {
      for (final track in trackRepository.getByMedia(syncId, mediaId)) {
        final manga = track.mangaId == null
            ? null
            : mangaRepository.findById(track.mangaId!);
        if (manga != null &&
            manga.itemType == itemType &&
            (manga.favorite ?? false)) {
          return manga.id;
        }
      }
    }
    for (final name in names) {
      if (name == null) continue;
      final key = showKey(name);
      if (key.name.isNotEmpty) {
        if (byName[key] case final id?) return id;
      }
    }
    return null;
  }

  Map<ShowKey, int> _read(ItemType itemType) => {
    for (final (id, name) in mangaRepository.favoriteNames(itemType))
      showKey(name ?? ''): id,
  };
}
