import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:mangayomi/utils/stream_throttle.dart';

extension on QueryBuilder<History, History, QFilterCondition> {
  QueryBuilder<History, History, QAfterFilterCondition> listed() =>
      not().offHistoryEqualTo(true);
}

class HistoryRepository {
  History? findListed(int mangaId) => isar.historys
      .where()
      .mangaIdEqualTo(mangaId)
      .filter()
      .listed()
      .findFirstSync();

  Stream<void> watchLazy() => dbWriteQueue.heard(isar.historys.watchLazy());

  Stream<void> watchKind(ItemType itemType) => dbWriteQueue.heard(
    isar.historys.where().itemTypeEqualTo(itemType).watchLazy(),
  );

  List<History> newestByItemType(ItemType itemType) => isar.historys
      .filter()
      .listed()
      .chapter((q) => q.manga((q) => q.itemTypeEqualTo(itemType)))
      .sortByDateDesc()
      .findAllSync();

  List<History> page(
    List<ItemType> kinds, {
    String search = '',
    required int offset,
    required int limit,
  }) => isar.historys
      .filter()
      .listed()
      .chapter(
        (q) => q.manga(
          (q) => q
              .anyOf(kinds, (q, kind) => q.itemTypeEqualTo(kind))
              .optional(search.isNotEmpty, (q) => q.namedLike(search)),
        ),
      )
      .sortByDateDesc()
      .offset(offset)
      .limit(limit)
      .findAllSync();

  List<History> getAllByIds(Iterable<int> ids) =>
      isar.historys.getAllSync(ids.toList()).nonNulls.toList();

  Set<int> mangaIdsByItemType(ItemType itemType) => isar.historys
      .filter()
      .listed()
      .chapter((q) => q.manga((q) => q.itemTypeEqualTo(itemType)))
      .mangaIdProperty()
      .findAllSync()
      .nonNulls
      .toSet();

  Stream<int> watchChangesOf(int mangaId) {
    var n = 0;
    return rereading(
      dbWriteQueue.heard(
        isar.historys.where().mangaIdEqualTo(mangaId).watchLazy(),
      ),
      () => ++n,
    );
  }

  bool isEmptyForManga(int? mangaId) => mangaId == null
      ? true
      : isar.historys.where().mangaIdEqualTo(mangaId).isEmptySync();

  History? findFirstByMangaId(int? mangaId) => mangaId == null
      ? null
      : isar.historys.where().mangaIdEqualTo(mangaId).findFirstSync();

  History? getLatestHistory([
    ItemType? itemType,
    Set<String> removedFolders = const {},
  ]) => isar.historys
      .filter()
      .listed()
      .chapterIdIsNotNull()
      .optional(
        itemType != null,
        (q) => q.group(
          (q) => q
              .itemTypeEqualTo(itemType!)
              .or()
              .chapter((q) => q.manga((q) => q.itemTypeEqualTo(itemType))),
        ),
      )
      .optional(
        removedFolders.isNotEmpty,
        (q) => q.chapter(
          (q) => q.manga((q) => q.outsideRemovedFolders(removedFolders)),
        ),
      )
      .sortByDateDesc()
      .findFirstSync();

  Future<History?> findByChapterIdAsync(int chapterId) =>
      isar.historys.where().chapterIdEqualTo(chapterId).findFirst();

  List<History> getAll() => isar.historys.filter().idIsNotNull().findAllSync();

  List<History> getChangedSince(int since) => isar.historys
      .where()
      .updatedAtGreaterThan(since, include: true)
      .findAllSync();

  History? getByClientId(int clientId) =>
      isar.historys.where().clientIdEqualTo(clientId).findFirstSync();

  Stream<List<History>> watchByItemTypeAndSearch(
    ItemType itemType,
    String search,
  ) => isar.historys
      .filter()
      .listed()
      .chapter(
        (q) =>
            q.manga((q) => q.itemTypeEqualTo(itemType).and().namedLike(search)),
      )
      .live();

  Future<List<Id>> getIdsByItemType(ItemType itemType) => isar.historys
      .filter()
      .listed()
      .chapter((q) => q.manga((q) => q.itemTypeEqualTo(itemType)))
      .idProperty()
      .findAll();

  Future<List<int?>> getReadingTimesByItemType(
    ItemType itemType, {
    bool inLibrary = false,
  }) => isar.historys
      .filter()
      .itemTypeEqualTo(itemType)
      .optional(
        inLibrary,
        (q) => q.chapter((q) => q.manga((q) => q.favoriteEqualTo(true))),
      )
      .readingTimeSecondsProperty()
      .findAll();

  List<History> getAllByMangaId(int? mangaId) => mangaId == null
      ? const []
      : isar.historys.where().mangaIdEqualTo(mangaId).findAllSync();

  int countByMangaIds(List<int> mangaIds) => isar.historys
      .filter()
      .listed()
      .anyOf(mangaIds, (q, id) => q.mangaIdEqualTo(id))
      .countSync();

  List<History> getAllByMangaIdSortedByDate(int? mangaId) =>
      isar.historys.filter().mangaIdEqualTo(mangaId).sortByDate().findAllSync();

  Future<void> readNow(Manga manga, Chapter chapter, {int seconds = 0}) =>
      writeTransaction(() {
        final now = DateTime.now().millisecondsSinceEpoch;
        if (!mangaRepository.markReadSync(manga.id!, now)) return;
        final history =
            findFirstByMangaId(manga.id) ??
            History(
              mangaId: manga.id,
              itemType: manga.itemType,
              chapterId: chapter.id,
              date: null,
              readingTimeSeconds: readingDayRepository.secondsKept(manga),
            );
        if (history.date == null || history.chapterId != chapter.id) {
          // Read the stored row, the reader's copy may already be read
          history.again = isar.chapters.getSync(chapter.id!)?.isRead ?? false;
        }
        history
          ..chapterId = chapter.id
          ..chapter.value = chapter
          ..date = '$now'
          ..offContinue = false
          ..offHistory = false
          ..updatedAt = now;
        if (seconds > 0) {
          history.readingTimeSeconds =
              (history.readingTimeSeconds ?? 0) + seconds;
        }
        isar.historys.putSync(history);
        history.chapter.saveSync();
      });

  Future<void> addTime(int mangaId, int seconds) => writeTransaction(() {
    final history = findFirstByMangaId(mangaId);
    if (history == null || seconds <= 0) return;
    isar.historys.putSync(
      history..readingTimeSeconds = (history.readingTimeSeconds ?? 0) + seconds,
    );
  });

  QueryBuilder<History, History, QAfterFilterCondition> _repeated() =>
      isar.historys.filter().againEqualTo(true).not().offContinueEqualTo(true);

  List<int> repeatedIds() =>
      _repeated().mangaIdProperty().findAllSync().nonNulls.toSet().toList();

  Stream<void> watchRepeated() => dbWriteQueue.heard(_repeated().watchLazy());

  Future<void> setOffContinue(int mangaId, bool off) => writeTransaction(() {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final history in getAllByMangaId(mangaId)) {
      isar.historys.putSync(
        history
          ..offContinue = off
          ..updatedAt = now,
      );
    }
  });

  Future<void> takeOff(List<int> ids) => writeTransaction(
    () => isar.historys.getAllSync(ids).nonNulls.forEach(_takeOff),
  );

  void _takeOff(History row) => isar.historys.putSync(
    row
      ..offHistory = true
      ..updatedAt = DateTime.now().millisecondsSinceEpoch,
  );

  Map<int, String?> datesOf(Iterable<int> ids) => {
    for (final id in ids) id: isar.historys.getSync(id)?.date,
  };

  Future<void> takeOffUnchanged(Map<int, String?> asOf) => writeTransaction(() {
    for (final MapEntry(key: id, value: date) in asOf.entries) {
      final row = isar.historys.getSync(id);
      if (row != null && row.date == date) _takeOff(row);
    }
  });

  void deleteSync(int id) => isar.historys.deleteSync(id);

  void putSync(History history) => isar.historys.putSync(history);

  void putAllSync(List<History> histories) =>
      isar.historys.putAllSync(histories);

  void clearSync() => isar.historys.clearSync();

  Future<void> moveChapterAsync(int from, Chapter to) async {
    for (final history
        in await isar.historys.where().chapterIdEqualTo(from).findAll()) {
      history
        ..chapterId = to.id
        ..chapter.value = to
        ..updatedAt = DateTime.now().millisecondsSinceEpoch;
      await isar.historys.put(history);
      await history.chapter.save();
    }
  }

  Future<T> writeTransaction<T>(T Function() body) =>
      dbWriteQueue.run(() => isar.writeTxnSync(body));
}

final historyRepository = HistoryRepository();
