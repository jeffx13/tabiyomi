import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/changed_part_repository.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/stream_throttle.dart';

class UpdateRepository {
  List<Update> getAll() => isar.updates.filter().idIsNotNull().findAllSync();

  List<Update> getChangedSince(int since) => isar.updates
      .where()
      .updatedAtGreaterThan(since, include: true)
      .findAllSync();

  Update? getByClientId(int clientId) =>
      isar.updates.where().clientIdEqualTo(clientId).findFirstSync();

  Update? findByMangaIdAndChapterName(int? mangaId, String? chapterName) => isar
      .updates
      .where()
      .mangaIdEqualTo(mangaId)
      .filter()
      .chapterNameEqualTo(chapterName)
      .findFirstSync();

  List<Update> getAllByMangaId(int? mangaId) => mangaId == null
      ? const []
      : isar.updates.where().mangaIdEqualTo(mangaId).findAllSync();

  Stream<List<Update>> watchUnreadByItemType(ItemType itemType) {
    final query = isar.updates
        .filter()
        .chapter(
          (q) =>
              q.manga((q) => q.itemTypeEqualTo(itemType).favoriteEqualTo(true)),
        )
        .chapter((c) => c.not().isReadEqualTo(true))
        .build();
    return _paced(query);
  }

  Stream<List<Update>> _paced(Query<Update> query) => rereading(
    dbWriteQueue.heard(query.watchLazy(fireImmediately: true)),
    query.findAllSync,
    pace: const Duration(milliseconds: 500),
  );

  Future<List<Id>> getIdsByItemType(ItemType itemType) => isar.updates
      .filter()
      .idIsNotNull()
      .chapter((q) => q.manga((q) => q.itemTypeEqualTo(itemType)))
      .idProperty()
      .findAll();

  Stream<List<Update>> watchUnreadExcludingHiddenItemTypes({
    required bool hideManga,
    required bool hideAnime,
    required bool hideNovel,
    required int since,
  }) => _paced(
    _unread(
      hideManga: hideManga,
      hideAnime: hideAnime,
      hideNovel: hideNovel,
      since: since,
    ).build(),
  );

  List<Update> getUnreadExcludingHiddenItemTypes({
    required bool hideManga,
    required bool hideAnime,
    required bool hideNovel,
    required int since,
  }) => _unread(
    hideManga: hideManga,
    hideAnime: hideAnime,
    hideNovel: hideNovel,
    since: since,
  ).findAllSync();

  QueryBuilder<Update, Update, QAfterFilterCondition> _unread({
    required bool hideManga,
    required bool hideAnime,
    required bool hideNovel,
    required int since,
  }) => isar.updates
      .filter()
      // Keep first, so only newer rows load links. Dates are stored as text
      .dateGreaterThan('$since')
      .and()
      .optional(
        hideManga,
        (q) => q.chapter(
          (c) => c.manga((m) => m.not().itemTypeEqualTo(ItemType.manga)),
        ),
      )
      .optional(
        hideAnime,
        (q) => q.chapter(
          (c) => c.manga((m) => m.not().itemTypeEqualTo(ItemType.anime)),
        ),
      )
      .optional(
        hideNovel,
        (q) => q.chapter(
          (c) => c.manga((m) => m.not().itemTypeEqualTo(ItemType.novel)),
        ),
      )
      .chapter(
        (c) =>
            c.not().isReadEqualTo(true).manga((m) => m.favoriteEqualTo(true)),
      );

  Set<int> mangaIdsByItemType(ItemType itemType) => isar.updates
      .filter()
      .chapter(
        (q) =>
            q.manga((q) => q.itemTypeEqualTo(itemType).favoriteEqualTo(true)),
      )
      .mangaIdProperty()
      .findAllSync()
      .nonNulls
      .toSet();

  // An empty anyOf would match every row
  Stream<List<Update>> watchByMangaIds(List<int> mangaIds) => mangaIds.isEmpty
      ? Stream.value(const [])
      : isar.updates
            .filter()
            .anyOf(mangaIds, (q, int id) => q.mangaIdEqualTo(id))
            .live();

  List<Update> getByMangaIds(List<int> mangaIds) => mangaIds.isEmpty
      ? const []
      : isar.updates
            .filter()
            .anyOf(mangaIds, (q, int id) => q.mangaIdEqualTo(id))
            .findAllSync();

  int countByMangaIds(List<int> mangaIds) => isar.updates
      .filter()
      .anyOf(mangaIds, (q, id) => q.mangaIdEqualTo(id))
      .countSync();

  Future<void> deleteAll(List<int> ids) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      for (final id in ids) {
        final clientId = isar.updates.getSync(id)?.clientId;
        isar.updates.deleteSync(id);
        changedPartRepository.recordRemoval(
          ActionType.removeUpdate,
          id,
          clientId,
        );
      }
    });
  });

  void putSync(Update update) => isar.updates.putSync(update);

  void deleteSync(int id) => isar.updates.deleteSync(id);

  void putAllSync(List<Update> updates) => isar.updates.putAllSync(updates);

  void clearSync() => isar.updates.clearSync();

  Future<void> putAllAsync(List<Update> updates) =>
      isar.updates.putAll(updates);
}

final updateRepository = UpdateRepository();

int countNewUpdates(Iterable<Update> updates, int lastSeenAt) =>
    updates.where((u) => (int.tryParse(u.date ?? '') ?? 0) > lastSeenAt).length;
