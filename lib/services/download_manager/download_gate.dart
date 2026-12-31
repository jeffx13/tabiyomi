import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:mangayomi/utils/connectivity.dart';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:mangayomi/services/download_manager/download_retry.dart';

final _scheduledDownloadIds = <int>{};

final scheduledDownloads = ValueNotifier<Set<int>>(const {});

final runningDownloads = ValueNotifier<Set<int>>(const {});

final downloadsPaused = ValueNotifier<bool>(false);

bool pausedByFullStorage = false;

final restingSources = ValueNotifier<Map<String, DateTime>>(const {});

final mobileDataAllowed = ValueNotifier<bool>(false);

final _startedDespitePause = <int>{};
final _pausedAlone = <int>{};
final _cancelled = <int>{};

void startDespitePause(int id) => _startedDespitePause.add(id);

bool isDownloadPausedAlone(int? id) => _pausedAlone.contains(id);

bool isDownloadPausedFor(int? id) =>
    _pausedAlone.contains(id) ||
    downloadsPaused.value && !_startedDespitePause.contains(id);

void clearStartedDespitePause() => _startedDespitePause.clear();

class DownloadsPausedException implements Exception {
  const DownloadsPausedException();

  @override
  String toString() => 'Downloads are paused';
}

class DownloadCancelledException implements Exception {
  const DownloadCancelledException();

  @override
  String toString() => 'Download cancelled';
}

enum DownloadWait { network, wifi }

final downloadWait = ValueNotifier<DownloadWait?>(null);

DownloadWait? downloadWaitFor(
  List<ConnectivityResult> connectivity, {
  required bool onlyOnWifi,
}) {
  if (connectivity.contains(ConnectivityResult.none)) {
    return DownloadWait.network;
  }
  return onlyOnWifi && !isUnmetered(connectivity) ? DownloadWait.wifi : null;
}

void markPausedAlone(Iterable<int> ids) =>
    _pausedAlone.addAll(ids.where(_scheduledDownloadIds.contains));

bool isDownloadScheduled(int? id) => _scheduledDownloadIds.contains(id);

void scheduleDownloads(Iterable<int> ids) {
  final before = _scheduledDownloadIds.length;
  _scheduledDownloadIds.addAll(ids);
  if (_scheduledDownloadIds.length != before) {
    scheduledDownloads.value = Set.unmodifiable(_scheduledDownloadIds);
  }
}

bool scheduleDownload(int id) {
  final added = _scheduledDownloadIds.add(id);
  if (added) scheduledDownloads.value = Set.unmodifiable(_scheduledDownloadIds);
  return added;
}

void unscheduleDownload(int? id) {
  _startedDespitePause.remove(id);
  _pausedAlone.remove(id);
  _cancelled.remove(id);
  if (_scheduledDownloadIds.remove(id)) {
    scheduledDownloads.value = Set.unmodifiable(_scheduledDownloadIds);
  }
}

Duration downloadStartDelay(int baseSeconds) {
  if (baseSeconds <= 0) return Duration.zero;
  final base = baseSeconds * 1000;
  final jitter = (base * (0.25 + Random().nextDouble() * 0.75)).round();
  return Duration(milliseconds: base + jitter);
}

Future<bool> markDownloadFailed(
  Chapter chapter, {
  String? reason,
  Duration? Function(int tries)? again,
}) async {
  final record = downloadRepository.getById(chapter.id!);
  if (record == null || (record.isDownload ?? false)) return false;
  final tries = (record.tries ?? 0) + 1;
  final wait = again?.call(tries);
  await downloadRepository.save(
    record
      ..isStartDownload = false
      ..succeeded = 0
      ..failed = 1
      ..tries = tries
      ..retryAt = wait == null
          ? null
          : DateTime.now().add(wait).millisecondsSinceEpoch
      ..error = reason,
  );
  return wait != null;
}

/// cancelDownloads deletes the record only after finding the files
bool isDownloadCancelled(Chapter chapter) =>
    _cancelled.contains(chapter.id) ||
    downloadRepository.getById(chapter.id!) == null;

String chapterSourceKey(Chapter chapter) {
  if (!chapter.manga.isLoaded) {
    try {
      chapter.manga.loadSync();
    } catch (_) {}
  }
  final m = chapter.manga.value;
  if (m?.source == null) return 'chapter-${chapter.id}';
  return '${m!.source}|${m.lang}|${m.sourceId}';
}

class _GateWaiter {
  _GateWaiter(this.id, this.sourceKey, this.completer)
    : start = null,
      byItself = false;

  _GateWaiter.offered(this.id, this.sourceKey, this.start, this.byItself)
    : completer = null;

  final int id;
  final String sourceKey;
  final Completer<void>? completer;
  final void Function()? start;
  final bool byItself;
}

class DownloadGate {
  DownloadGate._();
  static final DownloadGate instance = DownloadGate._();

  int _active = 0;
  int _maxConcurrent = 1;
  int _delaySeconds = 0;

  final _activeSources = <String, int>{};
  final List<_GateWaiter> _waiters = <_GateWaiter>[];

  final _refusals = <String, int>{};

  final _pace = <String, int>{};
  Timer? _restOver;

  final _held = <int, String>{};

  bool isHeld(int id) => _held.containsKey(id);

  Iterable<int> get offered => [
    for (final waiter in _waiters)
      if (waiter.start != null) waiter.id,
  ];

  void offer(
    Iterable<({int id, String sourceKey, bool byItself})> downloads, {
    required void Function(int id) start,
    required int maxConcurrent,
    required int delaySeconds,
  }) {
    _maxConcurrent = maxConcurrent < 1 ? 1 : maxConcurrent;
    _delaySeconds = delaySeconds;
    final known = {..._held.keys, for (final waiter in _waiters) waiter.id};
    final added = [
      for (final download in downloads)
        if (!known.contains(download.id) && !isDownloadScheduled(download.id))
          download,
    ];
    scheduleDownloads(added.map((download) => download.id));
    for (final (:id, :sourceKey, :byItself) in added) {
      _waiters.add(
        _GateWaiter.offered(id, sourceKey, () => start(id), byItself),
      );
    }
    _dispatch();
  }

  void giveUp(int id) {
    final sourceKey = _held.remove(id);
    if (sourceKey == null) return;
    unscheduleDownload(id);
    release(sourceKey);
  }

  void dropOffered({bool byItself = false}) {
    final dropped = [
      for (final waiter in _waiters)
        if (waiter.start != null && (!byItself || waiter.byItself)) waiter,
    ];
    _waiters.removeWhere(dropped.contains);
    for (final waiter in dropped) {
      unscheduleDownload(waiter.id);
    }
  }

  Future<void> acquire({
    required int id,
    required String sourceKey,
    required int maxConcurrent,
    required int delaySeconds,
  }) {
    if (isDownloadPausedFor(id)) {
      return Future.error(const DownloadsPausedException());
    }
    _maxConcurrent = maxConcurrent < 1 ? 1 : maxConcurrent;
    _delaySeconds = delaySeconds;
    final completer = Completer<void>();
    final waiter = _GateWaiter(id, sourceKey, completer);
    if (_held.remove(id) != null) {
      _begin(waiter);
    } else {
      _waiters.removeWhere((w) => w.id == id && w.start != null);
      _waiters.add(waiter);
    }
    _dispatch();
    return completer.future;
  }

  ({DateTime until, bool first}) rest(String sourceKey, {Duration? asked}) {
    final times = (_refusals[sourceKey] ?? 0) + 1;
    _refusals[sourceKey] = times;
    if (times == 1) {
      final pace = max(_delaySeconds, _pace[sourceKey] ?? 1);
      _pace[sourceKey] = max(_delaySeconds, min(pace * 2, 30));
    }
    final until = DateTime.now().add(restAfter(times, asked));
    restingSources.value = {...restingSources.value, sourceKey: until};
    _dispatch();
    return (until: until, first: times == 1);
  }

  void wake(String sourceKey) {
    if (!restingSources.value.containsKey(sourceKey)) return;
    restingSources.value = {...restingSources.value}..remove(sourceKey);
    _dispatch();
  }

  void succeeded(String sourceKey) => _refusals.remove(sourceKey);

  void _endRests() {
    final resting = restingSources.value;
    if (resting.isEmpty) return;
    final now = DateTime.now();
    final left = {
      for (final MapEntry(:key, :value) in resting.entries)
        if (value.isAfter(now)) key: value,
    };
    if (left.length < resting.length) restingSources.value = left;
    _restOver?.cancel();
    _restOver = left.isEmpty
        ? null
        : Timer(left.values.min.difference(now), _dispatch);
  }

  void _begin(_GateWaiter waiter) {
    final seconds = max(_delaySeconds, _pace[waiter.sourceKey] ?? 0);
    Future.delayed(downloadStartDelay(seconds), () {
      if (waiter.completer!.isCompleted) return;
      runningDownloads.value = {...runningDownloads.value, waiter.id};
      waiter.completer!.complete();
    });
  }

  void release(String sourceKey) {
    if (_active > 0) _active--;
    final id = _activeSources.remove(sourceKey);
    runningDownloads.value = {...runningDownloads.value}..remove(id);
    _dispatch();
  }

  void pause() => _turnAway((_) => true);

  void pauseAlone(Set<int> ids) {
    _turnAway(ids.contains);
    ids.where(isHeld).toList().forEach(giveUp);
  }

  void _turnAway(bool Function(int id) which) {
    final waiting = [
      for (final waiter in _waiters)
        if (which(waiter.id)) waiter,
    ];
    _waiters.removeWhere((waiter) => which(waiter.id));
    for (final waiter in waiting) {
      if (waiter.completer case final completer?) {
        if (!completer.isCompleted) {
          completer.completeError(const DownloadsPausedException());
        }
      } else {
        unscheduleDownload(waiter.id);
      }
    }
  }

  void cancel(int id) {
    if (isDownloadScheduled(id)) _cancelled.add(id);
    final cancelled = _waiters.where((w) => w.id == id).toList();
    _waiters.removeWhere((w) => w.id == id);
    for (final waiter in cancelled) {
      if (waiter.completer case final completer?) {
        completer.completeError(const DownloadCancelledException());
      } else {
        unscheduleDownload(id);
      }
    }
  }

  void _reorderWaiters() {
    if (_waiters.length < 2) return;
    final position = DownloadQueueOrder.positions();
    _waiters.sort((a, b) => position(a.id).compareTo(position(b.id)));
  }

  void _dispatch() {
    _endRests();
    if (_active < _maxConcurrent) _reorderWaiters();
    var i = 0;
    while (i < _waiters.length && _active < _maxConcurrent) {
      final waiter = _waiters[i];
      if (_activeSources.containsKey(waiter.sourceKey) ||
          restingSources.value.containsKey(waiter.sourceKey)) {
        i++;
        continue;
      }
      _waiters.removeAt(i);
      _active++;
      _activeSources[waiter.sourceKey] = waiter.id;
      if (waiter.start case final start?) {
        _held[waiter.id] = waiter.sourceKey;
        // Not from within the download that just ended
        scheduleMicrotask(start);
      } else {
        _begin(waiter);
      }
    }
  }
}
