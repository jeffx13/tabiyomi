import 'package:mangayomi/models/listed_season.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/discovery/search_target.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/services/trackers/seasons.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

class LibraryTitles {
  final _byName = <ItemType, Map<ShowKey, int>>{};
  final _seasons = <int, TitleSeasons>{};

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

  ({int read, bool all})? progressOf(
    int held, {
    Iterable<CatalogId> ids = const [],
    int? total,
  }) {
    final manga = mangaRepository.findById(held);
    if (manga == null) return null;
    final seasons = _seasons[held] ??= TitleSeasons.of(manga);
    final place = seasons.listed.indexWhere(
      (season) => ids.any((id) => season.isEntry(id.$1, id.$2)),
    );
    final recognition = ChapterRecognition();
    final all = <Object>{};
    final read = <Object>{};
    for (final chapter in seasons.chapters) {
      if (chapter.isExtra ?? false) continue;
      if (place >= 0) {
        final number = seasons.through(chapter);
        if (number == null || seasons.listed.placeOf(number) != place) continue;
      }
      final number = recognition.seasonAndNumberOf(manga.name ?? '', chapter);
      final Object key = number.$2 == null ? chapter.id! : number;
      all.add(key);
      if (chapter.isRead ?? false) read.add(key);
    }
    if (read.isEmpty) return null;
    return (read: read.length, all: read.length >= (total ?? all.length));
  }

  Map<ShowKey, int> _read(ItemType itemType) => {
    for (final (id, name) in mangaRepository.favoriteNames(itemType))
      showKey(name ?? ''): id,
  };
}
