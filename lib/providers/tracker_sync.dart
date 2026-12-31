import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;
import 'package:mangayomi/models/listed_season.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/models/tracker_ids.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/tracker_library_cache_repository.dart';
import 'package:mangayomi/services/after_undo.dart';
import 'package:mangayomi/services/trackers/anilist.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';
import 'package:mangayomi/services/trackers/local_tracker.dart';
import 'package:mangayomi/services/trackers/seasons.dart';
import 'package:mangayomi/services/trackers/source_links.dart';
import 'package:mangayomi/services/trackers/track_progress.dart';
import 'package:mangayomi/services/trackers/tracker_response.dart';
import 'package:mangayomi/services/trackers/trackers.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'tracker_sync.g.dart';

final trackersProvider = Provider(
  (ref) => Trackers(
    onSignedIn: () =>
        unawaited(ref.read(trackerSyncProvider.notifier).retryPending()),
  ),
);

typedef _Key = (int?, int?, int?);

_Key _keyOf(Track track) => (track.syncId, track.mangaId, track.season);

@Riverpod(keepAlive: true)
class TrackerSync extends _$TrackerSync {
  @override
  Set<int> build() => const {};

  bool _told = false;

  final cardsShown = <int>[];
  final _inFlight = <_Key, Future<void>>{};

  Future<Track> link(
    TrackSearch entry,
    int mangaId,
    ItemType itemType,
    int syncId, {
    int? season,
  }) {
    final key = (syncId, mangaId, season);
    _flush(key);
    final linked = trackRepository.findBySyncIdAndMangaId(
      syncId,
      mangaId,
      season: season,
    );
    if (linked != null && linked.mediaId == entry.mediaId) {
      return look(
        linked,
        itemType,
      ).then((_) => trackRepository.getById(linked.id!) ?? linked);
    }
    return _queued(key, () async {
      final local = syncId == TrackerProviders.local.syncId;
      var track = _trackOf(entry, mangaId, syncId, itemType)
        ..season = season
        ..unlisted = local ? null : true;
      // Pass a copy, the lookup writes into it
      final asked = track.copy();
      final held = await _find(asked, itemType);
      if (held != null) {
        track = held..unlisted = null;
      } else {
        track
          ..totalChapter = asked.totalChapter
          ..trackingUrl = asked.trackingUrl;
      }
      await trackRepository.saveLink(track..itemType = itemType);
      await _takeOff(mangaId, syncId, false);
      return track;
    });
  }

  final _waiting = <_Key, ({void Function() stop, void Function() run})>{};

  void _flush(_Key key) {
    final waiting = _waiting[key];
    if (waiting == null) return;
    waiting.stop();
    waiting.run();
  }

  Future<void> trackLocally(Manga manga) async {
    final track = newLocalTrack(manga, await manga.chapters.count());
    final tracker = _tracker(track, manga.itemType);
    await trackRepository.saveLink(
      await tracker.update(track, tracker.isManga)
        ..itemType = manga.itemType,
    );
  }

  Future<void> advance(Track row, ItemType itemType, {int? to}) =>
      _change(row, itemType, (track) {
        if (to == null || to > (track.lastChapterRead ?? 0)) {
          final now = DateTime.now().millisecondsSinceEpoch;
          advanceTrack(track, itemType, now, to: to);
        }
      });

  Future<void Function()> countOne(List<Track> rows, ItemType itemType) async {
    final undos = <void Function()>[];
    for (final row in rows) {
      final key = _keyOf(row);
      _flush(key);
      final old = _linked(row)?.copy();
      if (old == null) continue;
      final changed = await trackRepository.change(row, (track) {
        final before = track.copy();
        advanceTrack(track, itemType, DateTime.now().millisecondsSinceEpoch);
        if (track.differencesTo(before).isEmpty) return false;
        track.pendingSync = true;
        state = {...state, track.id!};
        return true;
      });
      if (!changed) continue;
      void run() {
        _waiting.remove(key);
        unawaited(_queued(key, () => _send(row.id!, itemType)));
      }

      final waiting = (stop: afterUndo(run), run: run);
      _waiting[key] = waiting;
      undos.add(() {
        if (_waiting[key] != waiting) return;
        _waiting.remove(key);
        waiting.stop();
        state = {...state}..remove(old.id);
        unawaited(
          trackRepository.saveIfLinked(old).then((_) async {
            if (old.pendingSync ?? false) {
              await _queued(key, () => _send(old.id!, itemType));
            }
          }),
        );
      });
    }
    return () {
      for (final undo in undos) {
        undo();
      }
    };
  }

  Future<void> change(
    Track row,
    ItemType itemType,
    void Function(Track track) apply,
  ) => _change(row, itemType, apply, byHand: true);

  Future<void> setProgress(Track row, ItemType itemType, int to) {
    final read = row.lastChapterRead ?? 0;
    final completed = row.status == TrackStatus.completed;
    return to > read && !completed
        ? advance(row, itemType, to: to)
        : change(row, itemType, (track) {
            track.lastChapterRead = to;
            if (completed && to < read) {
              track.status = itemType == ItemType.anime
                  ? TrackStatus.watching
                  : TrackStatus.reading;
            }
          });
  }

  Future<void> _change(
    Track row,
    ItemType itemType,
    void Function(Track track) apply, {
    bool byHand = false,
  }) async {
    final changed = await _keep(row, (track) {
      apply(track);
      return true;
    }, byHand: byHand);
    if (changed) await _queued(_keyOf(row), () => _send(row.id!, itemType));
  }

  Future<bool> _keep(
    Track row,
    bool Function(Track track) apply, {
    required bool byHand,
  }) {
    _flush(_keyOf(row));
    return trackRepository.change(row, (track) {
      final before = track.copy();
      if (!apply(track)) return false;
      final changes = track.differencesTo(before);
      final added = byHand && !before.onList;
      if (changes.isEmpty && !added) return false;
      if (byHand && before.onList) {
        track.changedByHand = {...?track.changedByHand, ...changes}.toList();
      }
      track.pendingSync = true;
      state = {...state, track.id!};
      return true;
    });
  }

  Future<void> add(
    Track row,
    ItemType itemType,
    TrackStatus status,
    int progress,
  ) => change(row, itemType, (track) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final planned =
        status == TrackStatus.planToRead || status == TrackStatus.planToWatch;
    track
      ..lastChapterRead = progress
      ..startedReadingDate = progress > 0 && !planned ? now : 0
      ..finishedReadingDate = 0;
    setStatus(track, status, now);
  });

  void Function() removeFromList(Track row, ItemType itemType) {
    final key = _keyOf(row);
    _flush(key);
    final old = (_linked(row) ?? row).copy();
    unawaited(trackRepository.saveIfLinked(_offList(old, itemType)));
    void run() {
      _waiting.remove(key);
      unawaited(
        _queued(key, () async {
          try {
            final held = await _find(old.copy(), itemType);
            if (held != null) {
              await _tracker(
                held,
                itemType,
              ).remove(held, itemType != ItemType.anime);
            }
          } catch (e, stack) {
            recordError(
              e,
              stack: stack,
              source: 'tracker',
              level: LogLevel.warning,
            );
            if (_linked(old) case final now? when !now.onList) {
              await trackRepository.saveIfLinked(old);
            }
            botToast(
              localizedMessage(
                (l10n) =>
                    l10n.tracker_remove_failed(trackInfos(old.syncId!).$2),
              ),
              second: 5,
            );
          } finally {
            await trackerLibraryCacheRepository.expireOwnLists(old.syncId!);
          }
        }),
      );
    }

    final waiting = (stop: afterUndo(run), run: run);
    _waiting[key] = waiting;
    return () {
      if (_waiting[key] != waiting) return;
      _waiting.remove(key);
      waiting.stop();
      unawaited(
        trackRepository
            .saveIfLinked(old)
            .then((_) => _queued(key, () => _send(old.id!, itemType))),
      );
    };
  }

  void Function() stopTracking(Track row) {
    final key = _keyOf(row);
    _flush(key);
    final old = (_linked(row) ?? row).copy();
    unawaited(trackRepository.delete(row));
    unawaited(_takeOff(old.mangaId!, old.syncId!, true));
    return () {
      unawaited(_takeOff(old.mangaId!, old.syncId!, false));
      unawaited(
        trackRepository
            .restore(old)
            .then((_) => _queued(key, () => _send(old.id!, old.itemType))),
      );
    };
  }

  Future<void> _takeOff(int mangaId, int syncId, bool off) =>
      mangaRepository.setTrackerIds(
        mangaId,
        (ids) => withTrackerTakenOff(
          ids,
          syncId,
          off,
          DateTime.now().millisecondsSinceEpoch,
        ),
      );

  Future<void> look(Track row, ItemType itemType) =>
      _look(row, itemType, (asked) => _find(asked, itemType));

  Future<void> lookAll(List<Track> rows) async {
    const itemType = ItemType.anime;
    final waiting = [
      for (final row in rows)
        if (_linked(row)?.pendingSync ?? false) row,
    ];
    await _sendAll(waiting, itemType);
    rows = rows.whereNot(waiting.contains).toList();
    if (rows.isEmpty) return;
    final tracker = _tracker(rows.first, itemType);
    if (rows.length == 1 || tracker is! Anilist) {
      for (final row in rows) {
        await look(row, itemType);
      }
      return;
    }
    final asOf = [for (final row in rows) _linked(row)?.updatedAt];
    final held = await tracker.findLibItems([
      for (final row in rows) row.copy(),
    ]);
    for (final (i, row) in rows.indexed) {
      await _look(
        row,
        itemType,
        (asked) async => _linked(row)?.updatedAt == asOf[i]
            ? held[i]
            : await _find(asked, itemType),
      );
    }
  }

  Future<void> _look(
    Track row,
    ItemType itemType,
    Future<Track?> Function(Track asked) ask,
  ) => _queued(_keyOf(row), () async {
    final stored = _linked(row);
    if (stored == null || _waiting.containsKey(_keyOf(row))) return;
    if (stored.pendingSync ?? false) return _send(stored.id!, itemType);
    final asked = stored.copy();
    final held = await ask(asked);
    await trackRepository.replace(
      stored,
      held != null
          ? (held..unlisted = null)
          : (_offList(stored, itemType)
              ..totalChapter = asked.totalChapter
              ..trackingUrl = asked.trackingUrl),
    );
  });

  Future<void> linkSeasons(
    Manga manga,
    List<ListedSeason> seasons,
    int syncId, {
    int watched = 0,
    bool edited = false,
  }) async => lookAll(
    await keepSeasons(manga, seasons, syncId, watched: watched, edited: edited),
  );

  Future<List<Track>> keepSeasons(
    Manga manga,
    List<ListedSeason> seasons,
    int syncId, {
    int watched = 0,
    bool edited = false,
  }) async {
    if (!edited) {
      seasons = seasons.keeping(
        mangaRepository.findById(manga.id!)?.listedSeasons ?? const [],
        syncId,
      );
    }
    // Set before the rows, their watchers read the seasons
    await mangaRepository.setSeasons(manga.id!, seasons);
    final rows = await trackRepository.setLinks(manga.id!, syncId, [
      for (final (i, season) in seasons.indexed)
        if (season.idOn(syncId) != null) seasonRow(manga, season, i, syncId),
    ]);
    for (final row in rows.where((row) => row.season! <= watched)) {
      await _keep(row, (track) {
        if (track.status == TrackStatus.completed) return false;
        final total = track.totalChapter ?? 0;
        track.status = TrackStatus.completed;
        if (total > 0) track.lastChapterRead = total;
        track.changedByHand = [
          TrackField.status,
          if (total > 0) TrackField.progress,
        ];
        return true;
      }, byHand: true);
    }
    await _takeOff(manga.id!, syncId, false);
    return rows;
  }

  Track? _linked(Track track) {
    final row = trackRepository.getById(track.id!);
    return row?.mediaId == track.mediaId ? row : null;
  }

  Future<void> settled() async {
    await dbWriteQueue.run(() {});
    while (_inFlight.isNotEmpty) {
      await Future.wait([..._inFlight.values]);
    }
  }

  /// Queue per entry, a slow old update must not overwrite a newer one
  Future<T> _queued<T>(_Key key, Future<T> Function() act) =>
      _queuedAll([key], act);

  Future<T> _queuedAll<T>(List<_Key> keys, Future<T> Function() act) {
    final run = Future.wait([for (final key in keys) ?_inFlight[key]])
        .then((_) => act());
    final done = run.then<void>((_) {}, onError: (_) {});
    for (final key in keys) {
      _inFlight[key] = done;
    }
    return run.whenComplete(() {
      for (final key in keys) {
        if (identical(_inFlight[key], done)) _inFlight.remove(key);
      }
    });
  }

  BaseTracker _tracker(Track track, ItemType itemType) =>
      ref.read(trackersProvider).of(track.syncId!, itemType);

  Future<Track?> _find(Track asked, ItemType itemType) {
    final tracker = _tracker(asked, itemType);
    return tracker.findLibItem(asked, tracker.isManga);
  }

  /// AniList allows only about 30 requests a minute
  Future<void> _sendAll(List<Track> rows, ItemType itemType) async {
    for (final some in rows.slices(50)) {
      final keys = [for (final row in some) _keyOf(row)];
      await _queuedAll(keys, () async {
        final waiting = [
          for (final row in some)
            if (!_waiting.containsKey(_keyOf(row)))
              if (_linked(row) case final now? when now.pendingSync ?? false)
                now,
        ];
        final entries = {for (final row in waiting) row.mediaId};
        if (waiting.length > 1 &&
            entries.length == waiting.length &&
            itemType == ItemType.anime &&
            await _sendTogether(waiting)) {
          return;
        }
        for (final row in waiting) {
          await _send(row.id!, itemType);
        }
      });
    }
  }

  Future<bool> _sendTogether(List<Track> rows) async {
    const itemType = ItemType.anime;
    final tracker = _tracker(rows.first, itemType);
    if (tracker is! Anilist) return false;
    try {
      // Pass copies, the lookup writes into them
      final looked = [for (final row in rows) row.copy()];
      final held = await tracker.findLibItems(looked);
      final entries = [
        for (final (i, row) in rows.indexed)
          _entryOf(row, held[i], held[i] ?? looked[i], itemType),
      ];
      await tracker.updateAll([
        for (final (i, row) in rows.indexed)
          if (!_isThere(row, held[i], entries[i]))
            (track: entries[i], before: held[i]),
      ], false);
      for (final (i, row) in rows.indexed) {
        await _keepSent(row, _sent(entries[i]), itemType);
      }
      return true;
    } catch (e, stack) {
      recordError(e, stack: stack, source: 'tracker', level: LogLevel.warning);
      if (e is TrackerHttpException && (e.isRefusal || e.statusCode == 200)) {
        return false;
      }
      _keptForLater(rows);
      return true;
    } finally {
      await trackerLibraryCacheRepository.expireOwnLists(rows.first.syncId!);
    }
  }

  void _keptForLater(List<Track> rows) {
    final syncId = rows.first.syncId!;
    state = {...state}..removeAll(rows.map((row) => row.id!));
    if (_told ||
        cardsShown.contains(syncId) ||
        trackRepository.findPreferenceBySyncId(syncId) == null ||
        rows.every((row) => trackRepository.getById(row.id!) == null)) {
      return;
    }
    _told = true;
    botToast(
      localizedMessage(
        (l10n) => l10n.tracker_update_pending(trackInfos(syncId).$2),
      ),
      second: 5,
    );
  }

  static bool _rated(Track row) =>
      row.changedByHand?.contains(TrackField.score) ?? false;

  static bool _isThere(Track row, Track? held, Track wanted) =>
      held != null && !_rated(row) && wanted.differencesTo(held).isEmpty;

  static Track _sent(Track entry) => entry
    ..unlisted = null
    ..pendingSync = false
    ..changedByHand = null;

  Future<void> _keepSent(Track row, Track next, ItemType itemType) async {
    if (!await trackRepository.replace(row, next) &&
        !_waiting.containsKey(_keyOf(row))) {
      await _send(row.id!, itemType);
    }
  }

  Future<void> _send(int id, ItemType itemType) async {
    final row = trackRepository.getById(id);
    if (row == null || !(row.pendingSync ?? false)) return;
    final syncId = row.syncId!;
    if (syncId != TrackerProviders.local.syncId &&
        trackRepository.findPreferenceBySyncId(syncId) == null) {
      state = {...state}..remove(id);
      return;
    }
    final isManga = itemType != ItemType.anime;
    var asked = false;
    Track? held, next;
    try {
      final Track entry;
      if (syncId == TrackerProviders.local.syncId) {
        entry = await _tracker(row, itemType).update(row.copy(), isManga);
      } else {
        // Pass a copy, the lookup writes into it
        final looked = row.copy();
        held = await _find(looked, itemType);
        asked = true;
        final wanted = _entryOf(row, held, held ?? looked, itemType);
        entry = _isThere(row, held, wanted)
            ? wanted
            : await _tracker(
                wanted,
                itemType,
              ).update(wanted, isManga, before: held, rated: _rated(row));
      }
      next = _sent(entry);
    } catch (e, stack) {
      recordError(e, stack: stack, source: 'tracker', level: LogLevel.warning);
      final signedIn = trackRepository.findPreferenceBySyncId(syncId) != null;
      if (signedIn && e is TrackerHttpException && e.isRefusal) {
        toastError(e, stack: stack, source: 'tracker');
        next = held != null
            ? _sent(held)
            : asked || row.unlisted == true
            ? _offList(row, itemType)
            : _sent(row.copy());
      } else {
        _keptForLater([row]);
      }
    } finally {
      await trackerLibraryCacheRepository.expireOwnLists(syncId);
    }
    if (next != null) await _keepSent(row, next, itemType);
  }

  Track _entryOf(Track row, Track? held, Track site, ItemType itemType) {
    final total = site.totalChapter ?? 0;
    final known = row.totalChapter ?? 0;
    var read = row.lastChapterRead ?? 0;
    if (total > 0 && total != known) {
      final manga = mangaRepository.findById(row.mangaId!);
      if (manga != null) {
        read = TitleSeasons.of(manga).recount(row, read, total);
      }
    }
    final wanted = row.copy()..lastChapterRead = read;
    if (row.status == TrackStatus.completed && known <= 0 && total > 0) {
      wanted
        ..lastChapterRead = total
        ..changedByHand = {...?row.changedByHand, TrackField.progress}.toList();
    }
    if (held != null) return withWaiting(held, wanted, itemType);
    wanted
      ..libraryId = null
      ..totalChapter = total
      ..trackingUrl = site.trackingUrl;
    final goingOn =
        row.status == TrackStatus.reading || row.status == TrackStatus.watching;
    if (row.status == TrackStatus.completed) {
      if (total > 0) wanted.lastChapterRead = total;
    } else if (goingOn && known <= 0 && total > 0 && read >= total) {
      setStatus(wanted, TrackStatus.completed, row.updatedAt ?? 0);
    }
    return wanted;
  }

  Future<void>? _retrying;

  Future<void> retryPending() =>
      // Not finally, with nothing waiting it runs before the assignment
      _retrying ??= _resend().whenComplete(() => _retrying = null);

  Future<void> _resend() async {
    final waiting = [
      for (final row in trackRepository.getPendingSync())
        if (trackRepository.findPreferenceBySyncId(row.syncId) != null) row,
    ];
    for (final MapEntry(key: (_, itemType), value: rows)
        in waiting.groupListsBy((row) => (row.syncId, row.itemType)).entries) {
      await _sendAll(rows, itemType);
    }
  }
}

Track seasonRow(Manga manga, ListedSeason season, int place, int syncId) =>
    Track(
      mangaId: manga.id,
      syncId: syncId,
      mediaId: season.idOn(syncId),
      season: place + 1,
      title: '${manga.name} · ${season.name}',
      trackingUrl: entryUrl(syncId, season.idOn(syncId)!, manga.itemType),
      lastChapterRead: 0,
      totalChapter: season.episodes ?? 0,
      score: 0,
      startedReadingDate: 0,
      finishedReadingDate: 0,
      status: TrackStatus.planToWatch,
      itemType: manga.itemType,
      unlisted: true,
    );

Track _offList(Track track, ItemType itemType) => track.copy()
  ..unlisted = true
  ..libraryId = null
  ..lastChapterRead = 0
  ..score = 0
  ..startedReadingDate = 0
  ..finishedReadingDate = 0
  ..pendingSync = false
  ..changedByHand = null
  ..status = itemType == ItemType.anime
      ? TrackStatus.planToWatch
      : TrackStatus.planToRead;

Track _trackOf(
  TrackSearch found,
  int mangaId,
  int syncId,
  ItemType? itemType,
) => Track(
  mangaId: mangaId,
  score: 0,
  syncId: syncId,
  mediaId: found.mediaId,
  trackingUrl: found.trackingUrl,
  title: found.title,
  lastChapterRead: 0,
  totalChapter: found.totalChapter,
  status: itemType == ItemType.anime
      ? TrackStatus.planToWatch
      : TrackStatus.planToRead,
  startedReadingDate: 0,
  finishedReadingDate: 0,
);
