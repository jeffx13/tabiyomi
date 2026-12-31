import 'dart:async';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/chapter_consolidation.dart';

bool needsDownload(Download? entry) =>
    entry == null ||
    !((entry.isDownload ?? false) || (entry.isStartDownload ?? false));

class DownloadRepository {
  Future<List<int>> getAllIds() =>
      isar.downloads.where().idProperty().findAll();

  List<Download> getAll() =>
      isar.downloads.filter().idIsNotNull().findAllSync();

  Download? getByChapterId(int? chapterId) =>
      chapterId == null ? null : isar.downloads.getSync(chapterId);

  Download? getById(int id) => isar.downloads.getSync(id);

  List<Download?> getByIds(List<int> ids) => isar.downloads.getAllSync(ids);

  Future<List<int>> downloadedIds() =>
      isar.downloads.where().isDownloadEqualTo(true).idProperty().findAll();

  // No anyOf: it copies the id list once per id
  Set<int> getDownloadedIdsAmong(List<int> chapterIds) => {
    for (final entry in getByIds(chapterIds))
      if (entry?.isDownload ?? false) entry!.id!,
  };

  Future<int> countDownloadedByFavoriteItemType(ItemType itemType) => isar
      .downloads
      .filter()
      .chapter(
        (q) =>
            q.manga((m) => m.favoriteEqualTo(true).itemTypeEqualTo(itemType)),
      )
      .isDownloadEqualTo(true)
      .count();

  Stream<List<Download>> watchDownloaded({Duration pace = Duration.zero}) =>
      isar.downloads.where().isDownloadEqualTo(true).live(pace: pace);

  Stream<void> watchDownloadedChanges() => dbWriteQueue.heard(
    isar.downloads.where().isDownloadEqualTo(true).watchLazy(),
  );

  List<Download> getCompleted() =>
      isar.downloads.where().isDownloadEqualTo(true).findAllSync();

  Future<void> restore(List<(Download, Chapter)> removed) => dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      for (final (record, chapter) in removed) {
        if (isar.downloads.getSync(record.id!) != null) continue;
        record.chapter.value = chapter;
        isar.downloads.putSync(record);
        record.chapter.saveSync();
      }
    }),
  );

  Stream<void> watchPendingStarted() => dbWriteQueue.heard(
    isar.downloads
        .filter()
        .idIsNotNull()
        .isDownloadEqualTo(false)
        .isStartDownloadEqualTo(true)
        .watchLazy(fireImmediately: true),
  );

  bool get hasPending => _any(downloaded: false);
  bool get hasDownloaded => _any(downloaded: true);

  bool _any({required bool downloaded}) => isar.downloads
      .where()
      .isDownloadEqualTo(downloaded)
      .limit(1)
      .isNotEmptySync();

  Stream<List<Download>> watchPending() =>
      isar.downloads.where().isDownloadEqualTo(false).live(pace: _pace);

  Stream<int> watchFailed() => isar.downloads
      .where()
      .isDownloadEqualTo(false)
      .filter()
      .failedGreaterThan(0)
      .retryAtIsNull()
      .not()
      .isStartDownloadEqualTo(true)
      .idProperty()
      .live(pace: _pace)
      .map((ids) => ids.length);

  static const _pace = Duration(milliseconds: 250);

  Future<List<Download>> getPendingStarted() => isar.downloads
      .filter()
      .idIsNotNull()
      .isDownloadEqualTo(false)
      .isStartDownloadEqualTo(true)
      .findAll();

  Future<Chapter?> enqueue(Chapter chapter, {bool? byItself}) => dbWriteQueue
      .run(() => isar.writeTxnSync(() => _enqueueSync(chapter, byItself)));

  Future<List<Chapter>> enqueueAll(
    List<Chapter> chapters, {
    bool? byItself,
    bool locked = false,
  }) => dbWriteQueue.run(() {
    return isar.writeTxnSync(() {
      final queued = <Chapter>[];
      for (final chapter in chapters) {
        if (!locked && chapter.locked != null) continue;
        final result = _enqueueSync(chapter, byItself);
        if (result != null) queued.add(result);
      }
      return queued;
    });
  });

  Chapter? _enqueueSync(Chapter chapter, bool? byItself) {
    final current =
        isar.chapters.getSync(chapter.id!) ??
        isar.chapters.getSync(resolveChapterAlias(isar, chapter.id!));
    if (current == null || current.mangaId != chapter.mangaId) return null;
    chapter = current;
    final existing = isar.downloads.getSync(chapter.id!);
    if (existing?.isDownload == true) return chapter;
    if (existing?.isStartDownload == true) {
      if (byItself == false && existing!.byItself == true) {
        isar.downloads.putSync(existing..byItself = false);
      }
      return chapter;
    }
    final download =
        existing ??
        Download(
          id: chapter.id,
          total: 100,
          succeeded: 0,
          failed: 0,
          isDownload: false,
          isStartDownload: true,
        );
    download
      ..succeeded = 0
      ..failed = 0
      ..error = null
      ..paused = null
      ..tries = null
      ..retryAt = null
      ..subtitlesMissing = null
      ..commentsMissing = null
      ..total = 100
      ..isDownload = false
      ..isStartDownload = true
      ..byItself = byItself ?? existing?.byItself ?? false
      ..chapter.value = chapter;
    isar.downloads.putSync(download);
    download.chapter.saveSync();
    return chapter;
  }

  Future<void> save(Download download) => dbWriteQueue.run(
    () => isar.writeTxnSync(() => isar.downloads.putSync(download)),
  );

  Future<void> change(int id, void Function(Download record) edit) =>
      dbWriteQueue.run(
        () => isar.writeTxnSync(() {
          final record = isar.downloads.getSync(id);
          if (record == null) return;
          edit(record);
          isar.downloads.putSync(record);
        }),
      );

  Future<void> pauseAll(Iterable<int> ids) => _changeAll(ids, (record) {
    final goes = record.isStartDownload == true || record.retryAt != null;
    if (record.isDownload == true || !goes) return;
    record
      ..isStartDownload = false
      ..failed = 0
      ..retryAt = null
      ..paused = true;
  });

  Future<void> tryAgain(Iterable<int> ids) => _changeAll(ids, (record) {
    if (record.retryAt == null) return;
    record
      ..isStartDownload = true
      ..failed = 0
      ..error = null
      ..retryAt = null;
  });

  Future<void> _changeAll(
    Iterable<int> ids,
    void Function(Download record) edit,
  ) => dbWriteQueue.run(
    () => isar.writeTxnSync(() {
      final records = isar.downloads.getAllSync([...ids]).nonNulls.toList()
        ..forEach(edit);
      isar.downloads.putAllSync(records);
    }),
  );

  List<Download> getToTryAgain() => isar.downloads
      .where()
      .isDownloadEqualTo(false)
      .filter()
      .retryAtIsNotNull()
      .findAllSync();

  Future<void> delete(int id) => dbWriteQueue.run(
    () => isar.writeTxnSync(() => isar.downloads.deleteSync(id)),
  );

  Future<void> deleteAll(List<int> ids) => dbWriteQueue.run(() {
    isar.writeTxnSync(() {
      for (final id in ids) {
        isar.downloads.deleteSync(id);
      }
    });
  });

  void putAllSync(List<Download> downloads) =>
      isar.downloads.putAllSync(downloads);

  void deleteSync(int id) => isar.downloads.deleteSync(id);

  void clearSync() => isar.downloads.clearSync();
}

final downloadRepository = DownloadRepository();
