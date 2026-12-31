import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/main_view/notification_actions.dart';
import 'package:mangayomi/providers/tracker_sync.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/background_work/away_pause.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/background_work/continued_work.dart';
import 'package:mangayomi/services/book_voice/listening.dart';
import 'package:mangayomi/services/background_work/download_work.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_limits.dart';
import 'package:mangayomi/services/library_updater.dart';
import 'package:mangayomi/services/new_chapters/new_chapters.dart';
import 'package:mangayomi/services/new_chapters/notification_channel.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';

class AppBackgroundWork {
  AppBackgroundWork(this._container);

  final ProviderContainer _container;
  bool _closed = false;

  bool _queuedAway = false;

  bool _downloadsPausedForBackground = false;
  late final _awayPause = AwayPause(
    pause: () {
      if (!ContinuedWork.covers(BackgroundWorkKind.libraryUpdate)) {
        _container.read(libraryUpdateProvider.notifier).hold();
      }
      if (ContinuedWork.covers(BackgroundWorkKind.download)) return;
      if (downloadsPaused.value || scheduledDownloads.value.isEmpty) return;
      pauseDownloads(remember: false);
      _downloadsPausedForBackground = true;
    },
    resume: () {
      if (_downloadsPausedForBackground) {
        _downloadsPausedForBackground = false;
        resumeDownloads(_container);
      }
      _container.read(libraryUpdateProvider.notifier).release();
    },
  );
  StreamSubscription<List<ConnectivityResult>>? _connectivity;

  void start() {
    _initNotification();
    _initNewChapters();
    scheduleTries(_container);
  }

  void leave() => _awayPause.leave();

  void comeBack() {
    _awayPause.comeBack();
    // Timers don't run while the device sleeps
    if (_queuedAway || downloadHold.value == DownloadHold.hours) {
      _queuedAway = false;
      startDownloads();
    }
    scheduleTries(_container);
  }

  void startDownloads() {
    if (_closed || downloadsPaused.value) return;
    runDownloads();
  }

  void runDownloads() {
    if (!_closed) restartQueue(_container);
  }

  void _initNotification() {
    DownloadWork.instance.start(
      onChange: () => unawaited(settleDownloadRound(_container)),
    );
    downloadsPaused.value =
        settingsRepository.current.downloadQueuePaused ?? false;
    _connectivity = Connectivity().onConnectivityChanged.listen((results) {
      if (!results.contains(ConnectivityResult.none) && !_closed) {
        unawaited(_container.read(trackerSyncProvider.notifier).retryPending());
      }
      final wait = downloadWait.value;
      if (wait == null) return;
      if (downloadWaitFor(results, onlyOnWifi: wait == DownloadWait.wifi) ==
          null) {
        downloadWait.value = null;
        startDownloads();
      }
    }, onError: (Object _) {});
    FlutterForegroundTask.addTaskDataCallback(BackgroundWork.handleAction);
    ContinuedWork.onEnded = (kind, {required byPerson}) {
      if (!byPerson) return _awayPause.recheck();
      if (kind == BackgroundWorkKind.libraryUpdate) {
        _container.read(libraryUpdateProvider.notifier).stop();
      } else if (kind == BackgroundWorkKind.listen) {
        BookListening.instance.stop();
      } else {
        pauseDownloads();
      }
    };
    BackgroundWork.onAction = (action) {
      switch (action) {
        case 'stop_library_update':
          _container.read(libraryUpdateProvider.notifier).stop();
        case 'cancel_downloads':
          unawaited(
            cancelDownloads(
              chapterRepository.getAllByIds([
                ...scheduledDownloads.value,
              ]).nonNulls,
            ),
          );
      }
    };
  }

  void _initNewChapters() {
    if (!NewChapterNotifications.isSupported) return;
    final stops = <Completer<void>>{};
    Future<T> stoppable<T>(Future<T> Function(Future<void> stop) run) {
      final stop = Completer<void>();
      stops.add(stop);
      return run(stop.future).whenComplete(() => stops.remove(stop));
    }

    NewChapterNotifications.channel.setMethodCallHandler((call) async {
      if (call.method == 'stop') {
        for (final stop in stops) {
          stop.complete();
        }
        stops.clear();
      }
      if (call.method == 'act' && !_closed) {
        await stoppable(
          (stop) =>
              runNotificationAction(_container, call.arguments, stop: stop),
        );
        if ((call.arguments as Map)['action'] == 'download') {
          _awayPause.pauseNow();
          _queuedAway = true;
        }
      }
      if (call.method != 'round' || _closed) return;
      final queued = await stoppable(
        (stop) => runRequestedRound(_container, call.arguments, stop: stop),
      );
      if (queued > 0) _queuedAway = true;
    });
    unawaited(
      NewChapterNotifications.schedule(
        settingsRepository.current.notifyNewChapters ?? false,
      ),
    );
  }

  void dispose() {
    _closed = true;
    DownloadWork.instance.dispose();
    _connectivity?.cancel();
    _awayPause.dispose();
    FlutterForegroundTask.removeTaskDataCallback(BackgroundWork.handleAction);
  }
}
