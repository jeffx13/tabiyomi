import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:mangayomi/services/sync_host/peer_pairing.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/providers/security_state_provider.dart';
import 'package:mangayomi/providers/settings_invalidation.dart';
import 'package:mangayomi/providers/sync_progress_provider.dart';
import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/services/sync/host_backups.dart';
import 'package:mangayomi/services/sync/storage/book_files.dart';
import 'package:mangayomi/services/sync/storage/storage_providers.dart';
import 'package:mangayomi/services/sync/storage/storage_sync.dart';
import 'package:mangayomi/services/sync/storage/sync_storage.dart';
import 'package:mangayomi/services/sync/sync_change_collector.dart';
import 'package:mangayomi/services/sync/sync_entity_applier.dart';
import 'package:mangayomi/services/sync/sync_transport.dart';
import 'package:mangayomi/services/sync/untold_removals.dart';
import 'package:shiori/shiori.dart';
import 'package:mangayomi/services/sync_host/sync_host_providers.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/utils/client_id.dart';
import 'package:mangayomi/utils/localized_message.dart';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';
part 'sync_server.g.dart';

@riverpod
class SyncServer extends _$SyncServer {
  final _entityApplier = const SyncEntityApplier();

  late SyncTransport _transport;

  final _movedTitles = <int>{};
  int _movedDownloads = 0;

  bool _again = false;

  bool _toldRefused = false;

  Future<void>? _copying;

  Future<void>? _running;

  bool get busy =>
      _running != null && ref.read(syncProgressProvider(syncId: syncId)).active;

  Future<void> settled() async {
    while (busy) {
      await _running;
    }
  }

  Future<void> alone(Future<void> Function() change) async {
    final progress = ref.read(syncProgressProvider(syncId: syncId).notifier);
    while (busy) {
      await _running;
    }
    final over = Completer<void>();
    _running = over.future;
    progress.begin();
    try {
      await change();
    } finally {
      progress.finish();
      over.complete();
      if (_again) {
        _again = false;
        unawaited(_syncUnlessBusy());
      }
    }
  }

  Future<void> forgetStorageDevice(String id) => alone(() async {
    final storage = await openStorageSync(ref);
    await storage.forget(id);
    _tellDamaged(storage.damaged);
  });

  Future<void> _syncUnlessBusy() async {
    final syncPrefs = ref.read(synchingProvider(syncId: syncId));
    if (!syncPrefs.syncOn) return;
    if (!syncPrefs.isConnected) return;
    if (ref.read(restoreSyncGuardProvider)) return;
    if (ref.read(syncProgressProvider(syncId: syncId)).active) {
      _again = true;
      return;
    }
    await startSync(null, true);
  }

  @override
  void build({required int syncId}) {
    ref.keepAlive();
  }

  Future<bool> startSync(
    AppLocalizations? l10n,
    bool silent, {
    bool upload = false,
    bool download = false,
    bool bypassRestoreGuard = false,
  }) async {
    if (!ref.mounted) return false;
    while (busy) {
      await _running;
      if (!ref.mounted) return false;
    }
    // A sync during a restore would pull the old state back
    if (!bypassRestoreGuard && ref.read(restoreSyncGuardProvider)) {
      if (!silent && l10n != null) {
        botToast(l10n.sync_restore_in_progress, second: 3);
      }
      return false;
    }
    if (!silent && l10n != null) {
      botToast(l10n.sync_starting, second: 500);
    }
    final progress = ref.read(syncProgressProvider(syncId: syncId).notifier);
    progress.begin();
    final over = Completer<void>();
    _running = over.future;
    BackgroundWork.begin(BackgroundWorkKind.sync);
    final awake = Object();
    if (!silent) KeepAwake.hold(awake);
    String? failure;
    try {
      _transport = await _openTransport();
      if (!ref.mounted) return false;
      // Rows added since launch may lack a client id
      await backfillMissingClientIds();
      if (!ref.mounted) return false;

      _unsent = const [];
      if (_transport case final StorageSync storage) {
        await storage.fetch(
          onFound: progress.addTotal,
          onRead: () => progress.addDone(1),
        );
        if (!ref.mounted) return false;
        _tellDamaged(storage.damaged);
        if (storage.tookNew) {
          await ref.read(bookFilesProvider.notifier).outdate();
        }
        if (!ref.mounted) return false;
      }
      final ok = upload
          ? await _uploadAll(DateTime.now().millisecondsSinceEpoch)
          : download
          ? await _syncLoop(since: 0, keepsDeletions: true)
          : await _incrementalSync();

      if (!ok) {
        if (!silent && l10n != null) {
          botToast(l10n.sync_failed, second: 5);
        }
        return false;
      }
      if (_transport case final StorageSync storage when ref.mounted) {
        await ref.read(bookFilesProvider.notifier).afterSync(storage, progress);
      }
      if (_transport case final PeerSyncTransport host when ref.mounted) {
        _copying ??= copyBackupToHost(
          ref,
          host.postSync,
          syncId: syncId,
        ).whenComplete(() => _copying = null);
      }
      if (ref.mounted) {
        ref.invalidate(synchingProvider(syncId: syncId));
      }
      if (_unsent.isNotEmpty) {
        final unsent = _unsent.join(', ');
        final error = 'Rows too long to sync were left out: $unsent';
        if (silent || l10n == null) {
          recordError(error, source: 'sync', level: LogLevel.warning);
        } else {
          toastError(
            error,
            source: 'sync',
            message: l10n.sync_rows_not_sent(unsent),
          );
          return true;
        }
      }
      if (!silent && l10n != null) {
        botToast(l10n.sync_finished, second: 2);
      }
      return true;
    } catch (error, stack) {
      final refusesUs =
          error is _SyncRefusedOf &&
          const {401, 403}.contains(error.refused.status);
      final away = error is SyncHostUnreachable;
      final storage = ref.mounted && _storage;
      failure = away
          ? SyncPreference.failureAway
          : error is StorageRefused
          ? '${SyncPreference.failureStorage}${error.problem.name}'
          : refusesUs
          ? SyncPreference.failureUnpaired
          : error is _SyncRefusedOf && error.refused.invalidRequest
          ? '${SyncPreference.failureRefused}${error.what}'
          : errorToastMessage(error, maxLength: 120);
      if (away) {
        if (!silent && l10n != null) {
          botToast(
            storage ? l10n.storage_away : l10n.device_sync_unreachable,
            second: 5,
          );
        }
      } else if (silent) {
        recordError(error, stack: stack, source: 'sync');
        if (refusesUs &&
            !_toldRefused &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          _toldRefused = true;
          botToast(
            localizedMessage((l10n) => l10n.sync_pair_again),
            second: 6,
            tone: ShioriToastTone.error,
          );
        }
      } else {
        toastError(
          error,
          stack: stack,
          source: 'sync',
          message: l10n == null
              ? null
              : error is StorageRefused
              ? storageProblemText(l10n, error.problem.name)
              : error is _SyncRefusedOf && error.refused.invalidRequest
              ? l10n.sync_refused(error.what)
              : refusesUs
              ? l10n.sync_pair_again
              : null,
        );
      }
      return false;
    } finally {
      _tellMoved();
      KeepAwake.release(awake);
      progress.finish();
      over.complete();
      final copying = _copying;
      if (copying == null) {
        BackgroundWork.end(BackgroundWorkKind.sync);
      } else {
        unawaited(
          copying.whenComplete(() {
            if (!ref.mounted ||
                !ref.read(syncProgressProvider(syncId: syncId)).active) {
              BackgroundWork.end(BackgroundWorkKind.sync);
            }
          }),
        );
      }
      if (_again) {
        _again = false;
        unawaited(_syncUnlessBusy());
      }
      // Keep last, so the sync is over if the app closes during this write
      if (failure != null && ref.mounted) {
        await ref
            .read(synchingProvider(syncId: syncId).notifier)
            .setFailing(failure);
      }
    }
  }

  Future<String>? _deviceName;

  static Map<String, dynamic> _readOn(Map<String, dynamic> rows, String name) =>
      {
        for (final MapEntry(:key, :value) in rows.entries)
          key: key == 'chapters' || key == 'histories'
              ? [
                  for (final row in value as List)
                    {...row as Map<String, dynamic>, 'readOn': name},
                ]
              : value,
      };

  Future<bool> _incrementalSync() {
    final prefs = ref.read(synchingProvider(syncId: syncId));
    if (prefs.restoredAt case final at?) return _uploadAll(at);
    final startedAt = DateTime.now().millisecondsSinceEpoch;
    return _syncLoop(
      since: prefs.since ?? 0,
      changed: ChangedRows.collect(prefs),
      startedAt: startedAt,
    );
  }

  static const _seenAll = 9007199254740991;

  /// Upload all changed rows before any pull, or devices end up different
  Future<bool> _syncLoop({
    required int since,
    ChangedRows? changed,
    int? startedAt,
    int? over,
    bool keepsDeletions = false,
    UntoldRemovals? deleted,
  }) async {
    final isNew = mangaRepository.countFavorites() == 0;
    final chunks = [...?changed?.chunked(maxRowsPerEntity)];
    final removals = changed?.removals;
    final gone = deleted ?? removals ?? UntoldRemovals.fromNow();
    final deviceName = await (_deviceName ??= thisDeviceName());
    var toldRemovals = removals == null;
    final progress = ref.read(syncProgressProvider(syncId: syncId).notifier);
    progress.addTotal(chunks.length);

    final prefs = ref.read(synchingProvider(syncId: syncId));
    // Read now, the run overwrites these when it ends
    final heldSince = prefs.since ?? 0;
    final rowsSince = since > 0 ? prefs.rowsSince : null;
    var passedOver = false;
    Map<String, String?>? cursors = since > 0
        ? {
            if (rowsSince != null)
              for (final entity in syncEntities) entity: '$rowsSince',
            if (prefs.picksSince == null) 'picks': '0',
          }
        : null;
    if (cursors?.isEmpty ?? false) cursors = null;
    String? sessionToken;
    var chunkIndex = 0;
    final waiting = <String, List<Map<String, dynamic>>>{};
    final ahead = <String, AheadRow>{};
    // Older hosts leave words, title choices and reading days out of responses
    var tookWords = false, tookPicks = false, tookDays = false;

    while (true) {
      if (!ref.mounted) return false;
      final hasChunk = chunkIndex < chunks.length;
      final onlySends = over != null && hasChunk;
      final body = <String, dynamic>{
        'since': onlySends ? _seenAll : since,
        'sessionToken': ?sessionToken,
        'cursors': ?onlySends ? null : cursors,
        if (hasChunk) ..._readOn(chunks[chunkIndex], deviceName),
      };
      if (hasChunk) chunkIndex += 1;

      final Map<String, dynamic> response;
      try {
        response = await _transport.postSync(body);
      } on SyncRefused catch (refused, stack) {
        Error.throwWithStackTrace(_SyncRefusedOf(refused, body), stack);
      }
      if (hasChunk) progress.addDone(1);
      tookWords |= response.containsKey('words');
      tookPicks |= response.containsKey('picks');
      tookDays |= response.containsKey('readingDays');
      if (response[syncHostNameKey] case final String name when ref.mounted) {
        if (fitDeviceName(name) case final fitted?) {
          await ref
              .read(synchingProvider(syncId: syncId).notifier)
              .rememberHostName(fitted);
        }
      }
      _trackDownloadProgress(progress, response);
      ahead.addAll(
        datedAhead(response, now: DateTime.now().millisecondsSinceEpoch),
      );

      if (over != null || since == 0) {
        final dropped = response.remove('tombstones') as Map?;
        passedOver |=
            dropped?.values.any((ids) => (ids as List).isNotEmpty) ?? false;
      }
      if (over != null) {
        // Keep histories, the host may have a later one from another device
        bool ours(Object? row) => (row as Map?)?['updatedAt'] == over;
        for (final entity in syncEntities.where((e) => e != 'histories')) {
          (response[entity] as List?)?.removeWhere(ours);
        }
        if (ours(response['settings'])) response.remove('settings');
      }
      final settingsChanged = await _entityApplier.apply(
        response,
        waiting: waiting,
        takeSettings: isNew,
        takeIds: changed == null,
        removals: gone,
        onMoved: (gone) {
          _movedTitles.addAll(gone.titles);
          _movedDownloads += gone.downloads;
        },
      );
      if (settingsChanged && ref.mounted) {
        invalidateSettingsDerivedProviders(ref);
      }
      sessionToken = response['sessionToken'] as String?;
      if (onlySends) continue;
      cursors = (response['cursors'] as Map?)?.cast<String, String?>();
      final hasMore = response['hasMore'] == true;

      if (chunkIndex >= chunks.length && !hasMore) {
        if (!toldRemovals) {
          toldRemovals = true;
          final told = removals!.requests(maxRowsPerEntity);
          if (told.isNotEmpty) {
            chunks.addAll(told);
            progress.addTotal(told.length);
            continue;
          }
        }
        final unapplied = waiting.values
            .expand((rows) => rows)
            .where((row) => !gone.holdsTitleOf(row))
            .length;
        if (unapplied > 0) {
          recordError(
            '$unapplied pulled rows belong to titles this device does not have',
            source: 'sync',
            level: LogLevel.warning,
          );
        }
        // Push to storage before this counts as synced
        if (_transport case final StorageSync storage) await storage.push();
        final syncedAt = response['syncedAt'] as int?;
        if (syncedAt != null) {
          final hold =
              (over != null || keepsDeletions) && passedOver && heldSince > 0;
          for (final MapEntry(:key, :value) in {...?changed?.dated}.entries) {
            if ((ahead[key]?.first ?? 0) <= value.first) ahead[key] = value;
          }
          await ref
              .read(synchingProvider(syncId: syncId).notifier)
              .setSynced(
                since: hold ? heldSince : syncedAt,
                rowsSince: hold ? syncedAt : null,
                sentAll: over != null,
                ahead: ahead,
                lastSync: DateTime.now().millisecondsSinceEpoch,
                uploadedFrom: startedAt,
                wordsSince: startedAt != null && tookWords ? startedAt : null,
                picksSince: startedAt != null && tookPicks ? startedAt : null,
                daysSince: startedAt != null && tookDays ? startedAt : null,
              );
          await removals?.clear();
        }
        _unsent = changed?.unsent ?? const [];
        if (removals?.anyCameBack ?? false) {
          return _syncLoop(since: 0, deleted: UntoldRemovals.read());
        }
        return true;
      }
    }
  }

  void _trackDownloadProgress(
    SyncProgress progress,
    Map<String, dynamic> response,
  ) {
    final totalCounts = response['totalCounts'] as Map?;
    if (totalCounts != null) {
      final sum = totalCounts.values.fold<int>(0, (a, b) => a + (b as int));
      progress.addTotal(sum);
    }
    const pagedKeys = [
      'categories',
      'manga',
      'chapters',
      'tracks',
      'histories',
      'updates',
      'words',
      'picks',
      'readingDays',
    ];
    final pageRows = pagedKeys.fold<int>(
      0,
      (a, key) => a + ((response[key] as List?)?.length ?? 0),
    );
    progress.addDone(pageRows);
  }

  /// Never delete on the host, an empty install would wipe other devices
  Future<bool> _uploadAll(int at) {
    final prefs = ref.read(synchingProvider(syncId: syncId));
    return _syncLoop(
      since: prefs.since ?? 0,
      changed: ChangedRows.collectAll(from: at, ahead: prefs.aheadRows),
      startedAt: DateTime.now().millisecondsSinceEpoch,
      over: at,
    );
  }

  bool get _storage =>
      ref.read(synchingProvider(syncId: syncId)).storage != null;

  void _tellDamaged(List<DamagedFile> files) {
    for (final file in files) {
      recordError(
        'A file of "${file.device}" in the storage cannot be read'
        '${file.newer ? ': a newer version wrote it' : ''}',
        source: 'sync',
        level: LogLevel.warning,
      );
      botToast(
        localizedMessage(
          (l10n) => file.newer
              ? l10n.storage_file_newer(file.device)
              : l10n.storage_file_damaged(file.device),
        ),
        second: 8,
        tone: ShioriToastTone.error,
      );
    }
  }

  void _tellMoved() {
    final titles = _movedTitles.length, downloads = _movedDownloads;
    _movedTitles.clear();
    _movedDownloads = 0;
    if (downloads == 0) return;
    botToast(
      localizedMessage((l10n) => l10n.sync_moved_downloads(titles, downloads)),
      second: 6,
    );
  }

  List<UnsentSyncRow> _unsent = const [];

  Future<SyncTransport> _openTransport() async {
    final prefs = ref.read(synchingProvider(syncId: syncId));
    if (prefs.storage != null) return openStorageSync(ref);
    if (prefs.server == SyncPreference.thisDeviceHost) {
      return LocalSyncTransport(await ref.read(syncHostEngineProvider.future));
    }
    if (prefs.hostFingerprint != null && prefs.peerAddresses.isNotEmpty) {
      return hostTransport(
        prefs,
        timeoutSeconds: 120,
        onReached: (address) {
          if (!ref.mounted) return;
          ref
              .read(synchingProvider(syncId: syncId).notifier)
              .rememberHostAddress(address);
        },
      );
    }
    throw StateError('This device syncs with no host');
  }
}

Future<void> autoSyncIfDue(dynamic ref, {int syncId = 1}) async {
  final syncPrefs = ref.read(synchingProvider(syncId: syncId));
  final autoSyncFrequency = syncPrefs.autoSyncFrequency;
  if (autoSyncFrequency <= 0) return;

  final now = DateTime.now().millisecondsSinceEpoch;
  final lastSync = syncPrefs.lastSync ?? 0;
  final elapsedMs = now - lastSync;
  if (elapsedMs < autoSyncFrequency * 1000) return;

  await syncIfIdle(ref, syncId: syncId);
}

Future<void> syncIfIdle(dynamic ref, {int syncId = 1}) async {
  if (!ref.read(appUnlockedStateProvider)) return;
  final SyncServer server = ref.read(
    syncServerProvider(syncId: syncId).notifier,
  );
  await server._syncUnlessBusy();
}

class _SyncRefusedOf implements Exception {
  _SyncRefusedOf(this.refused, Map<String, dynamic> body)
    : what = refused.describe(body);

  final SyncRefused refused;

  final String what;

  @override
  String toString() => '$refused: $what';
}
