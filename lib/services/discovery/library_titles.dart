import 'package:collection/collection.dart';
import 'package:mangayomi/models/listed_season.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/discovery/search_target.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/services/trackers/seasons.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

class LibraryTitles {
  final _byName = <ItemType, Map<ShowKey, int>>{};
  final _seasons = <int, TitleSeasons>{};

  int? find(
    ItemType itemType, {
    Iterable<CatalogId> ids = const [],
    Iterable<String?> names = const [],
  }) {
    final byName = _byName.putIfAbsent(itemType, () => _read(itemType));
    for (final id in ids) {
      if (linkTo(itemType, id)?.mangaId case final held?) return held;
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

  Track? linkTo(ItemType itemType, CatalogId id) {
    for (final track in trackRepository.getByMedia(id.$1, id.$2)) {
      final manga = track.mangaId == null
          ? null
          : mangaRepository.findById(track.mangaId!);
      if (manga != null &&
          manga.itemType == itemType &&
          (manga.favorite ?? false)) {
        return track;
      }
    }
    return null;
  }

  int unreadPast(Track link, int read) {
    final manga = mangaRepository.findById(link.mangaId!);
    final settings = settingsRepository.current;
    if (manga == null || manga.unreadChaptersCount(settings) == 0) return 0;
    final hidden = settings.filterScanlatorList
        ?.firstWhereOrNull((filter) => filter.mangaId == manga.id)
        ?.scanlators;
    final seasons = _seasonsOf(manga);
    final readHere = <double, bool>{};
    for (final chapter in seasons.chapters) {
      if ((chapter.isTrailer ?? false) ||
          (hidden?.contains(chapter.scanlator) ?? false)) {
        continue;
      }
      final number = seasons.numberOn(link, chapter);
      if (number == null || number <= read) continue;
      readHere[number] =
          (readHere[number] ?? false) || (chapter.isRead ?? false);
    }
    return readHere.values.where((read) => !read).length;
  }

  TitleSeasons _seasonsOf(Manga manga) =>
      _seasons[manga.id!] ??= TitleSeasons.of(manga);

  ({int read, bool all})? progressOf(
    int held, {
    Iterable<CatalogId> ids = const [],
    int? total,
  }) {
    final manga = mangaRepository.findById(held);
    if (manga == null) return null;
    final seasons = _seasonsOf(manga);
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
