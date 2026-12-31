import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/downloads_part.dart';
import 'package:mangayomi/modules/downloads/providers/download_provider.dart';
import 'package:mangayomi/providers/downloads_state_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_isolate_pool.dart';
import 'package:mangayomi/services/download_manager/download_limits.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:mangayomi/services/download_manager/download_round.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/file_size.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shiori/shiori.dart';
part 'download_queue.g.dart';

Future<DownloadWait?> connectionWait(bool onlyOnWifi) async {
  try {
    return downloadWaitFor(
      await Connectivity().checkConnectivity(),
      onlyOnWifi: onlyOnWifi,
    );
  } catch (_) {
    return null;
  }
}

void allowMobileData(ProviderContainer container) {
  mobileDataAllowed.value = true;
  if (downloadWait.value == DownloadWait.wifi) downloadWait.value = null;
  if (!downloadsPaused.value) restartQueue(container);
}

Future<bool> holdForConnection(bool onlyOnWifi) async {
  final wait = await connectionWait(onlyOnWifi);
  if (wait == null) return false;
  DownloadGate.instance.dropOffered();
  if (downloadWait.value != wait) {
    downloadWait.value = wait;
    botToast(
      localizedMessage(
        (l10n) => wait == DownloadWait.wifi
            ? l10n.downloads_are_limited_to_wifi
            : l10n.downloads_wait_for_network,
      ),
    );
  }
  return true;
}

void tellOfRest(String source, DateTime until) => botToast(
  localizedMessage((l10n) => '$source: ${l10n.too_many_requests}'),
  detail: localizedMessage(
    (l10n) => l10n.downloads_go_on_at(_clock(until.hour * 60 + until.minute)),
  ),
  actions: [
    ShioriToastAction(
      localizedMessage((l10n) => l10n.view),
      () => openDownloads(DownloadsPart.queue),
    ),
  ],
);

void Function()? _stopWaiting;

void _wakeAfter(ProviderContainer container, DownloadHold hold) {
  _stopWaiting?.call();
  if (hold == DownloadHold.hours) {
    final now = DateTime.now();
    final timer = Timer(
      nextDownloadHour(settingsRepository.current, now).difference(now),
      () => restartQueue(container),
    );
    _stopWaiting = timer.cancel;
    return;
  }
  late final StreamSubscription<void> changes;
  changes = downloadRepository.watchDownloadedChanges().listen((_) async {
    if (await isDownloadRoomFull()) return;
    unawaited(changes.cancel());
    restartQueue(container);
  });
  _stopWaiting = () => unawaited(changes.cancel());
}

Future<bool> holdForLimits(ProviderContainer container, int id) async {
  if (downloadRepository.getById(id)?.byItself != true) return false;
  final hold = await downloadHoldNow();
  if (hold == null) return false;
  downloadHold.value = hold;
  DownloadGate.instance.dropOffered(byItself: true);
  _wakeAfter(container, hold);
  return true;
}

void releaseDownloadLimits(ProviderContainer container) {
  _stopWaiting?.call();
  _stopWaiting = null;
  downloadHold.value = null;
  if (!downloadsPaused.value) restartQueue(container);
}

Future<bool> _allowedOverRoom() async {
  if (!await isDownloadRoomFull()) return true;
  final context = AppNavigator.context;
  if (context == null || !context.mounted) return true;
  final size = downloadRoom(settingsRepository.current).formattedFileSize();
  return showShioriConfirm(
    context,
    title: context.l10n.download_room_full,
    message: context.l10n.download_room_full_ask(size),
    confirmLabel: context.l10n.download,
    cancelLabel: context.l10n.cancel,
  );
}

final downloadRound = DownloadRound(
  queueEmpty: () async {
    if (scheduledDownloads.value.isNotEmpty) return false;
    final queued = await downloadRepository.getPendingStarted();
    return downloadHold.value == null
        ? queued.isEmpty
        : queued.every((download) => download.byItself ?? false);
  },
  stillFailed: (id) {
    final record = downloadRepository.getById(id);
    return record != null && hasFailed(record);
  },
  triesAgain: () => downloadRepository.getToTryAgain().isNotEmpty,
);

Timer? _nextTry;

void scheduleTries(ProviderContainer container) {
  _nextTry?.cancel();
  _nextTry = null;
  final waiting = downloadRepository.getToTryAgain();
  if (waiting.isEmpty) {
    downloadRetryDue.value = false;
    return;
  }
  final now = DateTime.now().millisecondsSinceEpoch;
  final next = waiting.map((record) => record.retryAt!).min - now;
  downloadRetryDue.value = next <= const Duration(minutes: 1).inMilliseconds;
  _nextTry = Timer(Duration(milliseconds: math.max(0, next)), () async {
    final due = DateTime.now().millisecondsSinceEpoch + 5000;
    await downloadRepository.tryAgain([
      for (final record in downloadRepository.getToTryAgain())
        if (record.retryAt! <= due) record.id!,
    ]);
    if (!downloadsPaused.value) {
      restartQueue(container);
      await container.read(processDownloadsProvider.future);
    }
    scheduleTries(container);
  });
}

({List<int> ids, void Function() close})? _failedCard;

Future<void> settleDownloadRound(ProviderContainer container) async {
  if (_failedCard case final card?
      when !card.ids.any(downloadRound.stillFailed)) {
    card.close();
    _failedCard = null;
  }
  if (mobileDataAllowed.value &&
      !downloadRound.triesAgain() &&
      await downloadRound.queueEmpty()) {
    mobileDataAllowed.value = false;
  }
  await downloadRound.settle(
    (done, ids) => _tellFailedDownloads(container, done, ids),
  );
}

Future<void> retryFailedDownloads(ProviderContainer container, List<int> ids) =>
    askAgain(
      container,
      chapterRepository
          .getAllByIds([...ids.where(downloadRound.stillFailed)])
          .nonNulls
          .toList(),
    );

Future<void> askAgain(
  ProviderContainer container,
  List<Chapter> chapters,
) async {
  if (chapters.isEmpty || !await _allowedOverRoom()) return;
  await _pausedOnesEnded(chapters);
  final queued = await downloadRepository.enqueueAll(
    chapters,
    byItself: false,
    locked: true,
  );
  for (final chapter in queued) {
    DownloadGate.instance.wake(chapterSourceKey(chapter));
    if (downloadsPaused.value) startDespitePause(chapter.id!);
  }
  BackgroundWork.startedByPerson(BackgroundWorkKind.download);
  restartQueue(container);
  await container.read(processDownloadsProvider.future);
}

Future<void> _pausedOnesEnded(List<Chapter> chapters) => Future.wait([
  for (final chapter in chapters)
    if (isDownloadPausedAlone(chapter.id)) _ended(chapter.id!),
]);

Future<void> pauseDownloadsOf(Iterable<Chapter> chapters) async {
  final ids = {for (final chapter in chapters) chapter.id!};
  markPausedAlone(ids);
  await downloadRepository.pauseAll(ids);
  DownloadGate.instance.pauseAlone(ids);
  ids.where(isDownloadScheduled).forEach(stopDownload);
}

String _saidOfFailed(int done, List<int> ids) {
  if (done == 0 && ids.length == 1) {
    final chapter = chapterRepository.getAllByIds(ids).single;
    final reason = downloadRepository.getById(ids.single)?.error;
    if (chapter != null && reason != null) {
      chapter.manga.loadSync();
      return localizedMessage(
        (l10n) => l10n.download_failed_for(
          nameOfChapter(chapter, chapter.manga.value, l10n),
          reason,
        ),
      );
    }
  }
  return localizedMessage(
    (l10n) => l10n.downloads_done_and_failed(done, ids.length),
  );
}

void _tellFailedDownloads(
  ProviderContainer container,
  int done,
  List<int> ids,
) {
  void show() {
    _failedCard?.close();
    _failedCard = (
      ids: ids,
      close: standingLine(
        ValueNotifier(
          ShioriToastLine(
            icon: Symbols.error_rounded,
            tone: ShioriToastTone.error,
            title: _saidOfFailed(done, ids),
            action: ShioriToastAction(
              localizedMessage((l10n) => l10n.retry),
              () {
                _failedCard?.close();
                retryFailedDownloads(container, ids);
              },
            ),
            other: ShioriToastAction(localizedMessage((l10n) => l10n.view), () {
              _failedCard?.close();
              openDownloads(DownloadsPart.queue);
            }),
            onClose: () => _failedCard?.close(),
            closeLabel: localizedMessage((l10n) => l10n.dismiss),
          ),
        ),
      ),
    );
  }

  final state = WidgetsBinding.instance.lifecycleState;
  if (state == null || state == AppLifecycleState.resumed) return show();
  late final AppLifecycleListener back;
  back = AppLifecycleListener(
    onResume: () {
      back.dispose();
      show();
    },
  );
}

Future<void> startDownload(
  ProviderContainer container,
  Chapter chapter, {
  bool? useWifi,
}) async {
  DownloadGate.instance.wake(chapterSourceKey(chapter));
  final record = downloadRepository.getByChapterId(chapter.id);
  if (record != null && isDownloadScheduled(record.id)) {
    if (!runningDownloads.value.contains(record.id)) {
      await downloadRepository.enqueue(chapter, byItself: false);
      await DownloadQueueOrder.putFirst(record.id!);
      return;
    }
    stopDownload(record.id);
    await _ended(record.id!);
    if (downloadRepository.getById(record.id!)?.isDownload == true) return;
  }
  if (!await _allowedOverRoom()) return;
  final queued = await downloadRepository.enqueue(chapter, byItself: false);
  if (queued == null) return;
  BackgroundWork.startedByPerson(BackgroundWorkKind.download);
  if (downloadsPaused.value) startDespitePause(queued.id!);
  final provider = downloadChapterProvider(chapter: queued, useWifi: useWifi);
  container.invalidate(provider);
  container.read(provider);
}

Future<void> _ended(int id) async {
  final ended = Completer<void>();
  void look() {
    if (!isDownloadScheduled(id) && !ended.isCompleted) ended.complete();
  }

  scheduledDownloads.addListener(look);
  look();
  await ended.future;
  scheduledDownloads.removeListener(look);
}

Future<List<Chapter>> queueDownloads(
  ProviderContainer container,
  List<Chapter> chapters, {
  String Function(AppLocalizations l10n)? note,
  bool undo = false,
}) async {
  String said(String Function(AppLocalizations l10n) message) =>
      localizedMessage((l10n) => [message(l10n), ?note?.call(l10n)].join('\n'));

  bool wants(Download? entry) =>
      needsDownload(entry) ||
      entry!.byItself == true && entry.isDownload != true;
  final missing = [
    for (final c in chapters)
      if (wants(downloadRepository.getByChapterId(c.id))) c,
  ];
  final wanted = missing.where((c) => c.locked == null).toList();
  if (wanted.isEmpty) {
    botToast(
      said(
        (l10n) => missing.isEmpty
            ? l10n.already_downloaded_or_queued
            : l10n.rest_is_locked,
      ),
      second: 3,
    );
    return const [];
  }
  if (!await _allowedOverRoom()) return const [];
  final before = {
    if (undo)
      for (final c in wanted) c.id!: ?downloadRepository.getByChapterId(c.id),
  };
  final queued = await downloadRepository.enqueueAll(wanted, byItself: false);
  final count = queued.length;
  BackgroundWork.startedByPerson(BackgroundWorkKind.download);
  restartQueue(container);
  if (count == 0) return queued;
  final anime = queued.every((chapter) {
    if (!chapter.manga.isLoaded) chapter.manga.loadSync();
    return chapter.manga.value?.itemType == ItemType.anime;
  });
  final view = ShioriToastAction(
    localizedMessage((l10n) => l10n.view),
    () => openDownloads(DownloadsPart.queue),
  );
  final resume = ShioriToastAction(
    localizedMessage((l10n) => l10n.resume_all_downloads),
    () {
      BackgroundWork.startedByPerson(BackgroundWorkKind.download);
      resumeDownloads(container);
    },
  );
  if (undo) {
    final kind = anime ? ItemType.anime : ItemType.manga;
    final titles = {for (final c in queued) c.mangaId}.length;
    botToast(
      said(
        (l10n) => [
          if (titles > 1)
            l10n.queued_of_titles(countOfChapters(l10n, kind, count), titles)
          else if (anime)
            l10n.n_episodes_queued(count)
          else
            l10n.n_chapters_queued(count),
          if (downloadsPaused.value) l10n.paused,
        ].join('\n'),
      ),
      tone: ShioriToastTone.success,
      actions: [
        ShioriToastAction(
          localizedMessage((l10n) => l10n.undo),
          () => unawaited(_takeBack(container, queued, before)),
        ),
        if (downloadsPaused.value) resume,
        view,
      ],
    );
    return queued;
  }
  if (downloadsPaused.value) {
    botToast(
      said(
        (l10n) => anime
            ? l10n.n_episodes_queued_paused(count)
            : l10n.n_chapters_queued_paused(count),
      ),
      actions: [resume, view],
    );
  } else {
    botToast(
      said(
        (l10n) => anime
            ? l10n.n_episodes_queued(count)
            : l10n.n_chapters_queued(count),
      ),
      second: note == null ? 3 : 10,
      tone: ShioriToastTone.success,
      actions: [view],
    );
  }
  return queued;
}

Future<void> _takeBack(
  ProviderContainer container,
  List<Chapter> queued,
  Map<int, Download> before,
) async {
  final (old, added) = (
    queued.where((c) => before.containsKey(c.id)).toList(),
    queued.where((c) => !before.containsKey(c.id)).toList(),
  );
  await pauseDownloadsOf(old);
  await cancelDownloads(added);
  await _pausedOnesEnded(old);
  for (final chapter in queued) {
    if (downloadRepository.getById(chapter.id!)?.isDownload ?? false) {
      await chapter.deleteDownloadedFiles();
    }
  }
  // Pass the chapters again, deleted records have lost their link
  await downloadRepository.deleteAll([for (final c in old) c.id!]);
  await downloadRepository.restore([for (final c in old) (before[c.id]!, c)]);
  restartQueue(container);
}

final downloadHeldChanges = Listenable.merge([
  downloadWait,
  downloadsPaused,
  downloadHold,
  scheduledDownloads,
  restingSources,
]);

enum DownloadState { running, failed, tryingAgain, waiting, paused, done }

DownloadState downloadStateOf(Download record) {
  if (record.isDownload == true) return DownloadState.done;
  if (record.isStartDownload != true && (record.failed ?? 0) > 0) {
    return record.retryAt == null
        ? DownloadState.failed
        : DownloadState.tryingAgain;
  }
  if (runningDownloads.value.contains(record.id)) return DownloadState.running;
  return record.paused == true || isDownloadPausedFor(record.id)
      ? DownloadState.paused
      : DownloadState.waiting;
}

bool hasFailed(Download record) =>
    downloadStateOf(record) == DownloadState.failed;

String? downloadHeldBy(
  AppLocalizations l10n,
  Download record,
  Chapter chapter,
) {
  final id = record.id;
  String at(DateTime time) => _clock(time.hour * 60 + time.minute);
  switch (downloadStateOf(record)) {
    case DownloadState.running || DownloadState.done:
      return null;
    case DownloadState.paused:
      return l10n.paused;
    case DownloadState.failed:
      return record.error ?? l10n.download_failed;
    case DownloadState.tryingAgain:
      return [
        ?record.error,
        l10n.tries_again_at(
          at(DateTime.fromMillisecondsSinceEpoch(record.retryAt!)),
        ),
      ].join(' · ');
    case DownloadState.waiting:
  }
  if (isDownloadScheduled(id)) {
    final until = restingSources.value.isEmpty
        ? null
        : restingSources.value[chapterSourceKey(chapter)];
    return until == null
        ? null
        : '${l10n.too_many_requests} · ${l10n.goes_on_at(at(until))}';
  }
  switch (downloadWait.value) {
    case DownloadWait.wifi:
      return l10n.waiting_for_wifi;
    case DownloadWait.network:
      return l10n.waiting_for_network;
    case null:
  }
  final hold = downloadHold.value;
  if (hold == null || record.byItself != true) return null;
  return switch (hold) {
    DownloadHold.room => l10n.waiting_for_room,
    DownloadHold.hours => l10n.waiting_until(
      _clock(downloadHours(settingsRepository.current).$1),
    ),
  };
}

String _clock(int minute) {
  final context = AppNavigator.context;
  final time = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
  return context == null || !context.mounted
      ? '${time.hour}:${'${time.minute}'.padLeft(2, '0')}'
      : time.format(context);
}

void stopDownload(int? id) {
  DownloadIsolatePool.instance.cancelTask('$id');
  DownloadIsolatePool.instance.cancelTask('m3u8_$id');
}

void pauseDownloads({bool remember = true, bool storageFull = false}) {
  if (downloadsPaused.value) return;
  pausedByFullStorage = storageFull;
  downloadsPaused.value = true;
  if (remember) {
    settingsRepository.update((s) => s.downloadQueuePaused = true);
  }
  DownloadGate.instance.pause();
  scheduledDownloads.value.forEach(stopDownload);
}

void releaseWifiWait(WidgetRef ref) {
  if (downloadWait.value != DownloadWait.wifi) return;
  downloadWait.value = null;
  if (downloadsPaused.value) return;
  ref.invalidate(processDownloadsProvider);
  ref.read(processDownloadsProvider);
}

bool downloadsKeepToWifi(Ref ref) =>
    !mobileDataAllowed.value && (ref.read(onlyOnWifiStateProvider) ?? false);

void resumeDownloads(ProviderContainer container) {
  downloadsPaused.value = false;
  clearStartedDespitePause();
  settingsRepository.update((s) => s.downloadQueuePaused = false);
  restartQueue(container);
}

Future<void> cancelQueue(ProviderContainer container) async {
  await cancelDownloads(
    chapterRepository.getAllByIds([
      ...scheduledDownloads.value,
      for (final record in downloadRepository.getToTryAgain()) record.id!,
    ]).nonNulls,
  );
  scheduleTries(container);
}

void restartQueue(ProviderContainer container) {
  container.invalidate(processDownloadsProvider);
  container.read(processDownloadsProvider);
  scheduleTries(container);
}

void _startQueued(ProviderContainer container, int id) {
  final record = downloadRepository.getById(id);
  record?.chapter.loadSync();
  final chapter = record?.chapter.value;
  if (chapter == null || record!.isStartDownload != true) {
    DownloadGate.instance.giveUp(id);
    return;
  }
  final provider = downloadChapterProvider(chapter: chapter);
  container.invalidate(provider);
  container.read(provider);
}

@riverpod
Future<void> processDownloads(Ref ref) async {
  final keepAlive = ref.keepAlive();
  final container = ref.container;
  try {
    final pending = DownloadQueueOrder.sorted(
      await downloadRepository.getPendingStarted(),
    );
    if (!ref.mounted) return;
    var waiting = [
      for (final record in pending)
        if (!isDownloadScheduled(record.id) && !isDownloadPausedFor(record.id))
          record,
    ];
    final hold = waiting.any((record) => record.byItself == true)
        ? await downloadHoldNow()
        : null;
    downloadHold.value = hold;
    if (hold != null) {
      _wakeAfter(container, hold);
      waiting = [
        for (final record in waiting)
          if (record.byItself != true) record,
      ];
    }
    if (waiting.isEmpty || !ref.mounted) return;
    if (await holdForConnection(downloadsKeepToWifi(ref))) {
      return;
    }
    if (!ref.mounted) return;
    final queued = <({int id, String sourceKey, bool byItself})>[];
    for (final record in waiting) {
      record.chapter.loadSync();
      final chapter = record.chapter.value;
      if (chapter == null) continue;
      queued.add((
        id: record.id!,
        sourceKey: chapterSourceKey(chapter),
        byItself: record.byItself == true,
      ));
    }
    final maxConcurrent = ref.read(allowConcurrentDownloadsStateProvider)
        ? ref.read(concurrentDownloadsStateProvider)
        : 1;
    DownloadIsolatePool.instance.grow(maxConcurrent);
    DownloadGate.instance.offer(
      queued,
      start: (id) => _startQueued(container, id),
      maxConcurrent: maxConcurrent,
      delaySeconds: ref.read(downloadDelaySecondsStateProvider),
    );
  } catch (error) {
    botToast(
      localizedMessage((l10n) => l10n.download_queue_start_failed('$error')),
    );
  } finally {
    keepAlive.close();
  }
}
