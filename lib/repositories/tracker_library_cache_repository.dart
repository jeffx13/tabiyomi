import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/models/tracker_library_cache.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';

String ownListsOf(int syncId) => '$syncId-own-';

class TrackerLibraryCacheRepository {
  TrackerLibraryCache? find(String key) =>
      isar.trackerLibraryCaches.getSync(fastHash(key));

  Future<void> put(String key, List<TrackSearch> tracks) => dbWriteQueue.run(
    () => isar.writeTxn(
      () => isar.trackerLibraryCaches.put(
        TrackerLibraryCache()
          ..key = key
          ..tracks = tracks
          ..savedAt = DateTime.now(),
      ),
    ),
  );

  Future<void> expire(Iterable<String> keys) => _expire(
    () async => [
      ...await isar.trackerLibraryCaches.getAll([
        for (final key in keys) fastHash(key),
      ]),
    ].nonNulls,
  );

  Future<void> expireOwnLists(int syncId) => _expire(
    () => isar.trackerLibraryCaches
        .filter()
        .keyStartsWith(ownListsOf(syncId))
        .findAll(),
  );

  Future<void> _expire(Future<Iterable<TrackerLibraryCache>> Function() find) =>
      dbWriteQueue.run(
        () => isar.writeTxn(() async {
          await isar.trackerLibraryCaches.putAll([
            for (final entry in await find()) entry..due = true,
          ]);
        }),
      );

  Future<void> deleteByTracker(int syncId) => dbWriteQueue.run(
    () => isar.writeTxn(
      () => isar.trackerLibraryCaches
          .filter()
          .keyStartsWith('$syncId-')
          .deleteAll(),
    ),
  );
}

final trackerLibraryCacheRepository = TrackerLibraryCacheRepository();
