import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/repositories/changed_part_repository.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/chapter_consolidation.dart';
import 'package:mangayomi/utils/stream_throttle.dart';

class ChapterRepository {
  Chapter getById(int id) => isar.chapters.getSync(id)!;

  Future<Chapter?> findById(int id) => isar.chapters.get(id);

  Chapter? findByIdSync(int id) => isar.chapters.getSync(id);

  // Query by link, the mangaId index is 50 times slower
  static QueryBuilder<Chapter, Chapter, QAfterWhereClause> _of(int mangaId) =>
      // ignore: invalid_use_of_protected_member
      QueryBuilder.apply(
        isar.chapters.where(),
        (query) => query.addWhereClause(
          LinkWhereClause(
            linkCollection: r'Manga',
            linkName: r'chapters',
            id: mangaId,
          ),
        ),
      );

  Chapter? findByMangaIdAndName(int? mangaId, String? name) => mangaId == null
      ? null
      : _of(mangaId).filter().nameEqualTo(name).findFirstSync();

  List<Chapter> getAll() => isar.chapters.filter().idIsNotNull().findAllSync();

  Set<int> mangaIdsWithReadChapters() => isar.chapters
      .filter()
      .isReadEqualTo(true)
      .mangaIdProperty()
      .findAllSync()
      .nonNulls
      .toSet();

  Future<Set<int>> mangaIdsWithUnreadChapters() async =>
      (await isar.chapters
              .where()
              .isReadNotEqualTo(true)
              .distinctByMangaId()
              .mangaIdProperty()
              .findAll())
          .nonNulls
          .toSet();

  List<Chapter> getChangedSince(int since) => isar.chapters
      .where()
      .updatedAtGreaterThan(since, include: true)
      .findAllSync();

  Chapter? getByClientId(int clientId) =>
      isar.chapters.where().clientIdEqualTo(clientId).findFirstSync();

  Future<List<Chapter>> getAllByMangaIds(Iterable<int?> mangaIds) => isar
      .chapters
      .filter()
      .anyOf(mangaIds, (q, id) => q.mangaIdEqualTo(id))
      .findAll();

  List<Chapter> getAllWithFileIn(String folder) =>
      isar.chapters.filter().archivePathContains(folder).findAllSync();

  List<Chapter?> getAllByIds(List<int> ids) => isar.chapters.getAllSync(ids);

  Future<List<Chapter?>> findAllByIdsAsync(List<int> ids) =>
      isar.chapters.getAll(ids);

  List<Chapter> getAllByMangaId(int? mangaId) =>
      mangaId == null ? const [] : _of(mangaId).findAllSync();

  List<String?> datesOf(int mangaId) =>
      _of(mangaId).dateUploadProperty().findAllSync();

  List<Chapter> datedLast(int mangaId, int count) =>
      _of(mangaId)
          .filter()
          .dateUploadIsNotEmpty()
          .sortByDateUploadDesc()
          .limit(count)
          .findAllSync();

  List<int> idsByMangaId(int? mangaId) =>
      mangaId == null ? const [] : _of(mangaId).idProperty().findAllSync();

  Set<int> countedIdsOf(int? mangaId) => mangaId == null
      ? const {}
      : _of(mangaId)
            .filter()
            .not()
            .isTrailerEqualTo(true)
            .idProperty()
            .findAllSync()
            .toSet();

  int countReadByMangaId(int? mangaId) => mangaId == null
      ? 0
      : _of(mangaId)
            .filter()
            .isReadEqualTo(true)
            .not()
            .isTrailerEqualTo(true)
            .countSync();

  int countLockedByMangaId(int? mangaId) =>
      mangaId == null ? 0 : _of(mangaId).filter().lockedIsNotNull().countSync();

  int countedByMangaId(int? mangaId, {List<String> without = const []}) =>
      mangaId == null
      ? 0
      : _withoutGroups(
          _of(mangaId).filter().not().isTrailerEqualTo(true),
          without,
        ).countSync();

  QueryBuilder<Chapter, Chapter, QAfterFilterCondition> _withoutGroups(
    QueryBuilder<Chapter, Chapter, QAfterFilterCondition> chapters,
    List<String> groups,
  ) => chapters.optional(
    groups.isNotEmpty,
    (q) => q.not().anyOf(groups, (q, group) => q.scanlatorEqualTo(group)),
  );

  int countByMangaId(int? mangaId) =>
      mangaId == null ? 0 : _of(mangaId).countSync();

  Future<int> countedByMangaIdAsync(int? mangaId) => mangaId == null
      ? Future.value(0)
      : _of(mangaId).filter().not().isTrailerEqualTo(true).count();

  Future<int> countUnreadByMangaId(int? mangaId) => mangaId == null
      ? Future.value(0)
      : _of(mangaId)
            .filter()
            .not()
            .isReadEqualTo(true)
            .not()
            .isTrailerEqualTo(true)
            .count();

  int unreadOf(int mangaId, {List<String> without = const []}) =>
      _withoutGroups(
        _of(mangaId)
            .filter()
            .not()
            .isReadEqualTo(true)
            .not()
            .isTrailerEqualTo(true),
        without,
      ).countSync();

  Future<int> countByFavoriteItemType(ItemType itemType) => isar.chapters
      .filter()
      .manga((q) => q.favoriteEqualTo(true).itemTypeEqualTo(itemType))
      .not()
      .isTrailerEqualTo(true)
      .count();

  Future<int> countReadByFavoriteItemType(ItemType itemType) => isar.chapters
      .filter()
      .manga((q) => q.favoriteEqualTo(true).itemTypeEqualTo(itemType))
      .isReadEqualTo(true)
      .not()
      .isTrailerEqualTo(true)
      .count();

  int countByMangaIds(List<int> mangaIds) => mangaIds.map(countByMangaId).sum;

  Stream<int> watchChanges({required Duration pace}) {
    var n = 0;
    return rereading(
      dbWriteQueue.heard(isar.chapters.watchLazy()),
      () => ++n,
      pace: pace,
    );
  }

  Stream<void> watchReadChanges() => dbWriteQueue.heard(
    isar.chapters.filter().isReadEqualTo(true).watchLazy(),
  );

  Stream<void> watchReadChangesOf(List<int> mangaIds) => dbWriteQueue.heard(
    isar.chapters
        .filter()
        .anyOf(mangaIds, (q, int id) => q.mangaIdEqualTo(id))
        .isReadEqualTo(true)
        .watchLazy(),
  );

  Map<int, int> countsByTitle() => _count(
    isar.chapters
        .filter()
        .not()
        .isTrailerEqualTo(true)
        .mangaIdProperty()
        .findAllSync(),
  );

  Map<int, int> unreadByTitle() => _count(
    isar.chapters
        .filter()
        .not()
        .isReadEqualTo(true)
        .not()
        .isTrailerEqualTo(true)
        .mangaIdProperty()
        .findAllSync(),
  );

  static Map<int, int> _count(List<int?> titles) {
    final counts = <int, int>{};
    for (final id in titles) {
      if (id != null) counts[id] = (counts[id] ?? 0) + 1;
    }
    return counts;
  }

  Set<int> startedTitles() {
    // "1" is the start position left by marking unread
    final begun = isar.chapters
        .filter()
        .lastPageReadIsNotEmpty()
        .and()
        .not()
        .lastPageReadEqualTo('1');
    final titles = begun.mangaIdProperty().findAllSync();
    final places = begun.lastPageReadProperty().findAllSync();
    return {
      ...isar.chapters
          .filter()
          .isReadEqualTo(true)
          .not()
          .isTrailerEqualTo(true)
          .mangaIdProperty()
          .findAllSync()
          .nonNulls,
      for (final (i, id) in titles.indexed)
        if (id != null && (double.tryParse(places[i] ?? '') ?? 0) > 0) id,
    };
  }

  Set<int> bookmarkedTitles() => isar.chapters
      .where()
      .isBookmarkedEqualTo(true)
      .mangaIdProperty()
      .findAllSync()
      .nonNulls
      .toSet();

  Set<int> titlesOf(Iterable<int> ids) => ids.isEmpty
      ? const {}
      : {
          for (final chapter in isar.chapters.getAllSync(ids.toList()))
            ?chapter?.mangaId,
        };

  Map<int, int> newestUploadByTitle() {
    final titles = isar.chapters.where().mangaIdProperty().findAllSync();
    final dates = isar.chapters.where().dateUploadProperty().findAllSync();
    final newest = <int, int>{};
    for (final (i, id) in titles.indexed) {
      final date = int.tryParse(dates[i] ?? '');
      if (id != null && date != null && date > (newest[id] ?? 0)) {
        newest[id] = date;
      }
    }
    return newest;
  }

  (int, int?) sizeOf(int mangaId) {
    // Isar's max() of ids is always null
    final ids = _of(mangaId).idProperty().findAllSync();
    return (ids.length, ids.lastOrNull);
  }

  bool anyMissingSince(int mangaId, int time) =>
      _of(mangaId)
          .filter()
          .unlistedSinceBetween(0, time)
          .not()
          .isUnlistedEqualTo(true)
          .isNotEmptySync();

  Chapter? lastCountedOf(int mangaId) {
    final ids = _of(mangaId)
        .filter()
        .not()
        .isExtraEqualTo(true)
        .idProperty()
        .findAllSync();
    return ids.isEmpty ? null : findByIdSync(ids.last);
  }

  // Watch the index, a link watcher fires for every chapter
  Stream<void> _changesOf(int mangaId, {required bool atOnce}) =>
      dbWriteQueue.heard(
        isar.chapters
            .where()
            .mangaIdEqualToAnyIsRead(mangaId)
            .watchLazy(fireImmediately: atOnce),
      );

  Stream<List<Chapter>> watchByMangaId(int mangaId) => rereading(
    _changesOf(mangaId, atOnce: true),
    () => _of(mangaId).findAll(),
  );

  Stream<int> watchChangesOf(int mangaId) {
    var n = 0;
    return rereading(_changesOf(mangaId, atOnce: false), () => ++n);
  }

  Set<String> scanlatorsOf(int mangaId) => {
    for (final name in _of(mangaId).scanlatorProperty().findAllSync())
      if (name != null && name.isNotEmpty) name,
  };

  Stream<List<String?>> watchNamesByMangaId(int mangaId) => isar.chapters
      .where()
      .mangaIdEqualToAnyIsRead(mangaId)
      .nameProperty()
      .live()
      .distinct(const ListEquality<String?>().equals);

  Future<void> save(Chapter chapter) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      chapter.updatedAt = DateTime.now().millisecondsSinceEpoch;
      isar.chapters.putSync(chapter);
    });
  });

  Future<void> setBookmarked(int id, bool bookmarked) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      final stored = isar.chapters.getSync(id);
      if (stored == null) return;
      isar.chapters.putSync(
        stored
          ..setBookmarked(bookmarked)
          ..touch(DateTime.now().millisecondsSinceEpoch),
      );
    });
  });

  Future<void> saveProgress(Chapter chapter) =>
      writeTransaction(() => putProgressSync(chapter));

  void putProgressSync(Chapter chapter) {
    if (chapter.id == null) return;
    final stored = findByIdSync(resolveChapterAlias(isar, chapter.id!));
    if (stored == null) return;
    isar.chapters.putSync(
      stored
        ..isRead = chapter.isRead
        ..lastPageRead = chapter.lastPageRead
        ..pageCount = chapter.pageCount ?? stored.pageCount
        ..duration = chapter.duration
        ..updatedAt = chapter.updatedAt,
    );
  }

  Future<void> copyPlace(Chapter from, int id) => writeTransaction(() {
    final stored = findByIdSync(resolveChapterAlias(isar, id));
    if (stored == null) return;
    isar.chapters.putSync(
      stored
        ..lastPageRead = from.lastPageRead
        ..duration = from.duration
        ..updatedAt = from.updatedAt,
    );
  });

  Future<void> saveSpot(
    int id,
    double spot, {
    required bool Function(String? lastPageRead) onPage,
  }) => writeTransaction(() {
    final stored = findByIdSync(id);
    if (stored == null || !onPage(stored.lastPageRead)) return;
    isar.chapters.putSync(
      stored
        ..pageSpot = spot
        ..pageSpotAt = stored.updatedAt,
    );
  });

  Future<void> markRead(List<int> ids) => writeTransaction(() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final chapters = isar.chapters.getAllSync(ids).nonNulls.toList();
    for (final c in chapters) {
      c
        ..isRead = true
        ..lastPageRead = '1'
        ..position = null
        ..updatedAt = now;
    }
    isar.chapters.putAllSync(chapters);
  });

  Future<void> putAll(List<Chapter> chapters) => dbWriteQueue.run(
    () => isar.writeTxnSync(() => isar.chapters.putAllSync(chapters)),
  );

  Future<void> putAllWithManga(List<Chapter> chapters, Manga manga) =>
      dbWriteQueue.run(() {
        isar.writeTxnSync(() {
          isar.chapters.putAllSync(chapters);
          final stored = manga.id == null
              ? null
              : isar.mangas.getSync(manga.id!);
          isar.mangas.putSync(stored ?? manga);
        });
      });

  Future<void> deleteAll(List<int> ids) => dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      for (final id in ids) {
        final clientId = isar.chapters.getSync(id)?.clientId;
        isar.chapters.deleteSync(id);
        _recordRemoval(id, clientId);
      }
    }),
  );

  // Call only after the consolidation transaction has committed
  void afterConsolidation(Map<int, Chapter> canonical, Map<int, int?> removed) {
    publishAliases(canonical);
    if (removed.isEmpty) return;
    isar.writeTxnSync(() {
      for (final e in removed.entries) {
        _recordRemoval(e.key, e.value);
      }
    });
  }

  void _recordRemoval(int id, int? clientId) => changedPartRepository
      .recordRemoval(ActionType.removeChapter, id, clientId);

  void deleteSync(int id) => isar.chapters.deleteSync(id);

  int putSync(Chapter chapter) => isar.chapters.putSync(chapter);

  void putAllSync(List<Chapter> chapters) => isar.chapters.putAllSync(chapters);

  void clearSync() {
    clearChapterAliases(isar);
    isar.chapters.clearSync();
  }

  Chapter resolveForReading(Chapter chapter) {
    final current = isar.chapters.getSync(
      resolveChapterAlias(isar, chapter.id!),
    );
    return current != null && current.mangaId == chapter.mangaId
        ? current
        : chapter;
  }

  void Function() retainForReading(Chapter chapter) =>
      retainReadingChapter(isar, chapter.id!);

  Set<int> openIds() => readingChapterIds(isar);

  void publishAliases(Map<int, Chapter> canonical) =>
      publishChapterAliases(isar, canonical);

  Future<int> putAsync(Chapter chapter) => isar.chapters.put(chapter);

  Future<void> putAllAsync(List<Chapter> chapters) =>
      isar.chapters.putAll(chapters);

  Future<void> removeAllAsync(List<int> ids) => isar.chapters.deleteAll(ids);

  Future<ChapterConsolidation> consolidateDuplicatesAsync(
    List<Chapter> chapters, {
    required String mangaName,
    required int now,
    required bool Function(int) isScheduled,
    Future<List<Directory>> Function(Chapter, {Settings? settings})?
    resolveDirectories,
  }) => consolidateChapterDuplicates(
    isar,
    chapters,
    mangaName: mangaName,
    now: now,
    isScheduled: isScheduled,
    resolveDirectories: resolveDirectories,
  );

  Future<T> writeTransaction<T>(T Function() body) =>
      dbWriteQueue.run(() => isar.writeTxnSync(body));

  Future<T> writeTransactionAsync<T>(Future<T> Function() body) =>
      dbWriteQueue.run(() => isar.writeTxn(body));
}

final chapterRepository = ChapterRepository();
