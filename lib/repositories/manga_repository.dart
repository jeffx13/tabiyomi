import 'dart:async';

import 'package:collection/collection.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/device_local_settings.dart';
import 'package:mangayomi/models/listed_season.dart';
import 'package:mangayomi/repositories/changed_part_repository.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/manga_identity.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/utils/pinyin.dart';
import 'package:mangayomi/utils/stream_throttle.dart';

extension TitleFilters on QueryBuilder<Manga, Manga, QFilterCondition> {
  QueryBuilder<Manga, Manga, QAfterFilterCondition> namedLike(String search) {
    final all = isar.mangas.where();
    final names = all.nameProperty().findAllSync();
    final ids = all.idProperty().findAllSync();
    final spelled = [
      for (final (i, name) in names.indexed)
        if (isSpelledLike(name ?? '', search)) ids[i],
    ];
    return group((q) {
      final named = q.nameContains(search, caseSensitive: false);
      return spelled.isEmpty
          ? named
          : named.or().anyOf(spelled, (q, id) => q.idEqualTo(id));
    });
  }

  QueryBuilder<Manga, Manga, QAfterFilterCondition> outsideRemovedFolders(
    Set<String> removed,
  ) => allOf(
    removed,
    (q, name) => q.not().group(
      (g) => g.isLocalArchiveEqualTo(true).and().linkStartsWith('$name/'),
    ),
  );
}

class MangaRepository {
  Manga getById(int id) => isar.mangas.getSync(id)!;

  Manga? findById(int id) => isar.mangas.getSync(id);

  Future<Manga?> findByIdAsync(int id) => isar.mangas.get(id);

  Future<Manga> findOrCreate(Manga manga, {required String? lang}) =>
      dbWriteQueue.run(
        () => isar.writeTxnSync(() {
          final found = matchBrowsedTitle(
            isar.mangas
                .where()
                .sourceEqualTo(manga.source)
                .filter()
                .langEqualTo(lang)
                .findAllSync(),
            manga,
          );
          if (found != null) return found;
          manga.updatedAt = DateTime.now().millisecondsSinceEpoch;
          isar.mangas.putSync(manga);
          return manga;
        }),
      );

  List<Manga> getAll() => isar.mangas.where().findAllSync();

  List<Manga> getChangedSince(int since) => isar.mangas
      .where()
      .updatedAtGreaterThan(since, include: true)
      .findAllSync();

  Manga? getByClientId(int clientId) =>
      isar.mangas.where().clientIdEqualTo(clientId).findFirstSync();

  Manga? findByLinkAndItemType(String link, ItemType itemType) => isar.mangas
      .filter()
      .linkEqualTo(link)
      .and()
      .itemTypeEqualTo(itemType)
      .findFirstSync();

  Manga? findBySourceLinkAndItemType(
    String? source,
    String? lang,
    String link,
    ItemType itemType,
  ) {
    final found = isar.mangas
        .where()
        .sourceEqualTo(source)
        .filter()
        .linkEqualTo(link)
        .itemTypeEqualTo(itemType)
        .findAllSync();
    return found.where((m) => m.lang == lang).firstOrNull ??
        found
            .where((m) => (lang ?? '').isEmpty || (m.lang ?? '').isEmpty)
            .firstOrNull;
  }

  Manga? findByName(String name, ItemType itemType) {
    final found = isar.mangas
        .filter()
        .nameEqualTo(name)
        .itemTypeEqualTo(itemType)
        .standsForIsNull()
        .findAllSync();
    return found.where((m) => m.favorite ?? false).firstOrNull ??
        found.firstOrNull;
  }

  List<Manga> titlesAt(Source source, Set<String> links) => isar.mangas
      .where()
      .sourceEqualTo(source.name)
      .filter()
      .langEqualTo(source.lang)
      .itemTypeEqualTo(source.itemType)
      .anyOf(links, (q, link) => q.linkEqualTo(link))
      .findAllSync()
      .where((m) => m.sourceId == null || m.sourceId == source.id)
      .toList();

  Future<Manga?> findLocalByLink(String link, ItemType itemType) => isar.mangas
      .filter()
      .sourceEqualTo('local')
      .and()
      .linkEqualTo(link)
      .and()
      .itemTypeEqualTo(itemType)
      .findFirst();

  List<Manga> getNamesakes(Manga manga) => isar.mangas
      .where()
      .sourceEqualTo(manga.source)
      .filter()
      .nameEqualTo(manga.name, caseSensitive: false)
      .langEqualTo(manga.lang)
      .itemTypeEqualTo(manga.itemType)
      .not()
      .idEqualTo(manga.id)
      .findAllSync();

  List<Manga> getLocalByItemType(ItemType itemType) => isar.mangas
      .filter()
      .sourceEqualTo('local')
      .and()
      .itemTypeEqualTo(itemType)
      .findAllSync();

  Future<List<Manga>> getAllLocal() => isar.mangas
      .filter()
      .sourceEqualTo("local")
      .or()
      .linkContains("Mangayomi/local")
      .or()
      .linkContains("Mangayomi\\local")
      .findAll();

  List<Manga?> getAllByIds(List<int> ids) => isar.mangas.getAllSync(ids);

  Stream<List<int>> watchLibraryIdsByItemTypeAndSearch(
    ItemType itemType,
    String search, {
    Set<String> removedFolders = const {},
  }) => isar.mangas
      .filter()
      .favoriteEqualTo(true)
      .itemTypeEqualTo(itemType)
      .namedLike(search)
      .and()
      .outsideRemovedFolders(removedFolders)
      .idProperty()
      .live();

  List<Manga> getNonFavorites() {
    final tracked = trackRepository.mangaIdsBySyncId(
      TrackerProviders.local.syncId,
    );
    return isar.mangas
        .filter()
        .favoriteEqualTo(false)
        .findAllSync()
        .where((manga) => !tracked.contains(manga.id))
        .toList();
  }

  List<Manga> getFavoritesAnd(Set<int> ids) => [
    ...getFavorites(),
    for (final manga in getAllByIds(ids.toList()))
      if (manga != null && !(manga.favorite ?? false)) manga,
  ];

  List<Manga> getByItemTypeNames(Iterable<ItemType?> itemTypes) => isar.mangas
      .filter()
      .anyOf(
        itemTypes,
        (q, element) =>
            element == null ? q.idIsNull() : q.itemTypeEqualTo(element),
      )
      .findAllSync();

  List<Manga> getLocalArchive() =>
      isar.mangas.filter().isLocalArchiveEqualTo(true).findAllSync();

  List<Manga> getBySourceLocalOrArchive() => isar.mangas
      .filter()
      .sourceEqualTo("local")
      .or()
      .sourceEqualTo("archive")
      .findAllSync();

  Stream<List<Manga>> watchLocalByItemType(ItemType itemType) => isar.mangas
      .filter()
      .itemTypeEqualTo(itemType)
      .group(
        (q) => q
            .sourceEqualTo("local")
            .or()
            .linkContains("Mangayomi/local")
            .or()
            .linkContains("Mangayomi\\local"),
      )
      .live();

  List<Manga> getFavorites() =>
      isar.mangas.where().favoriteEqualToAnyItemType(true).findAllSync();

  Stream<void> watchLazy() => dbWriteQueue.heard(isar.mangas.watchLazy());

  int countFavorites() =>
      isar.mangas.where().favoriteEqualToAnyItemType(true).countSync();

  bool isLibraryEmpty() =>
      countFavorites() == 0 &&
      isar.mangas
          .filter()
          .isLocalArchiveEqualTo(true)
          .and()
          .not()
          .sourceEqualTo(openedVideoSource)
          .isEmptySync();

  List<Manga> getByItemType(ItemType itemType) =>
      isar.mangas.filter().itemTypeEqualTo(itemType).findAllSync();

  Future<int> countFavoritesByItemType(ItemType itemType) =>
      isar.mangas.where().favoriteItemTypeEqualTo(true, itemType).count();

  Future<List<int>> getCompletedFavoriteIds(ItemType itemType) => isar.mangas
      .where()
      .favoriteItemTypeEqualTo(true, itemType)
      .filter()
      .statusEqualTo(Status.completed)
      .idProperty()
      .findAll();

  Future<List<Manga>> getFavoritesNonLocalArchiveByItemType(
    ItemType itemType,
  ) => isar.mangas
      .where()
      .favoriteItemTypeEqualTo(true, itemType)
      .filter()
      .isLocalArchiveEqualTo(false)
      .findAll();

  List<Manga> getFavoritesNonLocalArchive() => isar.mangas
      .where()
      .favoriteEqualToAnyItemType(true)
      .filter()
      .isLocalArchiveEqualTo(false)
      .findAllSync();

  QueryBuilder<Manga, Manga, QAfterFilterCondition> _favoritesOf(
    Source source,
  ) => isar.mangas
      .where()
      .favoriteItemTypeEqualTo(true, source.itemType)
      .filter()
      .isLocalArchiveEqualTo(false)
      .group(
        (q) => q
            .sourceIdEqualTo(source.id)
            .or()
            .group(
              (q) => q
                  .sourceEqualTo(source.name, caseSensitive: false)
                  .langEqualTo(source.lang),
            ),
      );

  bool hasFavoritesOfType(ItemType type) =>
      isar.mangas.where().favoriteItemTypeEqualTo(true, type).isNotEmptySync();

  List<Manga> getFavoritesOf(Source source) =>
      _favoritesOf(source).findAllSync();

  Iterable<(int, String?)> favoriteNames(ItemType itemType) {
    final titles = isar.mangas.where().favoriteItemTypeEqualTo(true, itemType);
    return IterableZip<Object?>([
      titles.idProperty().findAllSync(),
      titles.nameProperty().findAllSync(),
    ]).map((row) => (row[0] as int, row[1] as String?));
  }

  List<Manga> getFavoritesByItemType(ItemType itemType) =>
      isar.mangas.where().favoriteItemTypeEqualTo(true, itemType).findAllSync();

  Future<void> setReleasePlan(int id, String? plan) => _change(id, (manga) {
    if (manga.releasePlan == plan) return false;
    manga.releasePlan = plan;
    return true;
  });

  Future<void> setSeasons(int id, List<ListedSeason> seasons) =>
      _change(id, (manga) {
        final said = ListedSeason.encode(seasons);
        if (manga.seasons == said) return false;
        manga.seasons = said;
        return true;
      });

  Future<void> setTrackerIds(int id, String? Function(String? ids) change) =>
      _change(id, (manga) {
        final ids = change(manga.trackerIds);
        if (ids == manga.trackerIds) return false;
        manga.trackerIds = ids;
        return true;
      });

  Future<List<int>> setStandsFor(int id, int? libraryId) =>
      writeTransaction(() {
        final manga = isar.mangas.getSync(id);
        if (manga == null) return const [];
        final others = [
          if (libraryId != null)
            for (final other in _standingAt(
              libraryId,
              manga.source,
              manga.sourceId,
            ).findAllSync())
              if (other.id != id) other,
        ];
        if (others.isEmpty && manga.standsFor == libraryId) return const [];
        isar.mangas.putAllSync([
          for (final other in others) other..standsFor = null,
          manga..standsFor = libraryId,
        ]);
        return [for (final other in others) other.id!];
      });

  Manga? stoodFor(Manga opened) =>
      opened.favorite == true || opened.standsFor == null
      ? null
      : findById(opened.standsFor!);

  Future<Manga?> standingAt(int id, Source source) =>
      _standingAt(id, source.name, source.id).findFirst();

  QueryBuilder<Manga, Manga, QAfterFilterCondition> _standingAt(
    int id,
    String? source,
    int? sourceId,
  ) => isar.mangas
      .where()
      .sourceEqualTo(source)
      .filter()
      .sourceIdEqualTo(sourceId)
      .standsForEqualTo(id);

  Future<List<Manga>> standingFor(int id) =>
      isar.mangas.filter().standsForEqualTo(id).findAll();

  Future<void> setCover(
    int id, {
    List<int>? image,
    String? url,
    String? stamp,
  }) => _change(id, (manga) {
    manga
      ..customCoverImage = image
      ..customCoverFromTracker = url
      ..coverStamp = stamp;
    return true;
  });

  Future<void> _change(int id, bool Function(Manga manga) change) =>
      dbWriteQueue.run(
        () => isar.writeTxnSync(() {
          final manga = isar.mangas.getSync(id);
          if (manga == null || !change(manga)) return;
          isar.mangas.putSync(
            manga..updatedAt = DateTime.now().millisecondsSinceEpoch,
          );
        }),
      );

  Stream<List<Manga>> watchCalendarFavorites(
    ItemType itemType, {
    required Duration pace,
  }) => isar.mangas
      .where()
      .favoriteItemTypeEqualTo(true, itemType)
      .filter()
      .not()
      .isLocalArchiveEqualTo(true)
      .live(pace: pace);

  Stream<List<Manga>> watchBySourceAndLang(String? source, String? lang) => isar
      .mangas
      .where()
      .sourceEqualTo(source)
      .filter()
      .langEqualTo(lang)
      .live();

  Stream<Manga?> watchById(int id) => rereading(
    dbWriteQueue.heard(isar.mangas.watchObjectLazy(id, fireImmediately: true)),
    () => isar.mangas.get(id),
  );

  Stream<List<Manga>> watchFavorites(
    ItemType itemType, {
    int? categoryId,
    Set<String> removedFolders = const {},
    Duration pace = Duration.zero,
  }) {
    final base = isar.mangas
        .where()
        .favoriteItemTypeEqualTo(true, itemType)
        .filter()
        .outsideRemovedFolders(removedFolders);
    return categoryId == null
        ? base.live(pace: pace)
        : base
              .categoriesIsNotEmpty()
              .categoriesElementEqualTo(categoryId)
              .live(pace: pace);
  }

  Future<void> removeFromLibrary(Manga manga) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      if (manga.isImported) {
        wipeManga(manga);
      } else {
        manga.favorite = false;
        manga.updatedAt = DateTime.now().millisecondsSinceEpoch;
        isar.mangas.putSync(manga);
      }
    });
  });

  Future<int> setInLibrary(List<int> ids, bool inLibrary) =>
      dbWriteQueue.run(() {
        final now = DateTime.now().millisecondsSinceEpoch;
        isar.writeTxnSync(() {
          final mangas = isar.mangas.getAllSync(ids).nonNulls.toList();
          for (final manga in mangas) {
            if (inLibrary && manga.isLocalArchive == true) {
              isar.chapters.putAllSync([
                for (final chapter
                    in isar.chapters
                        .where()
                        .mangaIdEqualToAnyIsRead(manga.id)
                        .findAllSync())
                  chapter..updatedAt = now,
              ]);
            }
            manga
              ..favorite = inLibrary
              ..updatedAt = now;
          }
          isar.mangas.putAllSync(mangas);
        });
        return now;
      });

  Future<void> putAll(List<Manga> mangas) =>
      dbWriteQueue.run(() => isar.writeTxn(() => isar.mangas.putAll(mangas)));

  Future<void> save(Manga manga) => dbWriteQueue.run(
    () => isar.writeTxn(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      manga.updatedAt = now;
      final id = manga.id;
      if (manga.isLocalArchive == true &&
          manga.favorite == true &&
          id != null &&
          id != Isar.autoIncrement &&
          (await isar.mangas.get(id))?.favorite != true) {
        final chapters = await isar.chapters
            .where()
            .mangaIdEqualToAnyIsRead(id)
            .findAll();
        for (final chapter in chapters) {
          chapter.updatedAt = now;
        }
        await isar.chapters.putAll(chapters);
      }
      await isar.mangas.put(manga);
    }),
  );

  Future<void> bindSource(int id, int? sourceId) => dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      final manga = isar.mangas.getSync(id);
      if (manga != null) isar.mangas.putSync(manga..sourceId = sourceId);
    }),
  );

  /// Don't set updatedAt, it beats newer edits from other devices
  bool markReadSync(int id, int time) {
    final manga = isar.mangas.getSync(id);
    if (manga == null) return false;
    isar.mangas.putSync(manga..lastRead = time);
    return true;
  }

  Future<void> delete(int id) => dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      final manga = isar.mangas.getSync(id);
      if (manga != null) wipeManga(manga);
    }),
  );

  int putSync(Manga manga) => isar.mangas.putSync(manga);

  void putAllSync(List<Manga> mangas) => isar.mangas.putAllSync(mangas);

  void clearSync() => isar.mangas.clearSync();

  Future<int> putAsync(Manga manga) => isar.mangas.put(manga);

  Future<T> writeTransaction<T>(T Function() body) =>
      dbWriteQueue.run(() => isar.writeTxnSync(body));

  Future<T> writeTransactionAsync<T>(
    Future<T> Function() body, {
    void Function()? afterCommit,
  }) => dbWriteQueue.run(() async {
    final result = await isar.writeTxn(body);
    // Publish id redirects before the next write can use an old id
    afterCommit?.call();
    return result;
  });

  void Function(int id)? onDeleted;

  void tellDeleted(Manga title) => scheduleMicrotask(() {
    final now = findById(title.id!);
    if (now == null ||
        now.itemType != title.itemType ||
        (now.link ?? now.name) != (title.link ?? title.name)) {
      onDeleted?.call(title.id!);
    }
  });

  Future<void> wipeMangas(List<Manga> mangas) => dbWriteQueue.run(() {
    isar.writeTxnSync(() => mangas.forEach(wipeManga));
  });

  Future<void> forgetHere(List<Manga> mangas) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      for (final manga in mangas) {
        _keepTime(manga);
        deleteWithChildrenSync(manga.id!);
      }
    });
  });

  void wipeManga(Manga manga) {
    _keepTime(manga);
    deleteWithChildrenSync(manga.id!);
    changedPartRepository.recordRemoval(
      ActionType.removeItem,
      manga.id,
      manga.clientId,
    );
  }

  void _keepTime(Manga manga) {
    final seconds = isar.historys
        .where()
        .mangaIdEqualTo(manga.id)
        .readingTimeSecondsProperty()
        .findAllSync()
        .nonNulls
        .sum;
    final stored = seconds > 0 ? findById(manga.id!) : null;
    if (stored != null) readingDayRepository.keepSync(stored, seconds);
  }

  void deleteWithChildrenSync(int id) {
    if (findById(id) case final title?) tellDeleted(title);
    isar.historys.where().mangaIdEqualTo(id).deleteAllSync();
    isar.updates.where().mangaIdEqualTo(id).deleteAllSync();
    isar.tracks.where().mangaIdEqualToAnyItemType(id).deleteAllSync();
    final chapterIds = [
      for (final chapter in chapterRepository.getAllByMangaId(id)) chapter.id!,
    ];
    isar.downloads.deleteAllSync(chapterIds);
    isar.chapters.deleteAllSync(chapterIds);
    isar.mangas.deleteSync(id);
    settingsRepository.forgetSync((s) => s.forgetTitle(id));
  }
}

final mangaRepository = MangaRepository();
