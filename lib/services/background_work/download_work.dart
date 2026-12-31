import 'dart:async';

import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_live.dart';
import 'package:mangayomi/services/download_manager/download_round.dart';
import 'package:mangayomi/services/keep_awake.dart';

class DownloadWork {
  DownloadWork._();

  static final instance = DownloadWork._();

  final _seen = <int>{};
  StreamSubscription<void>? _progress;

  Timer? _due;

  bool get _going =>
      scheduledDownloads.value.isNotEmpty || downloadRetryDue.value;

  void start({required void Function() onChange}) {
    scheduledDownloads.addListener(_onScheduled);
    downloadRetryDue.addListener(_onScheduled);
    downloadLive.addListener(_report);
    _progress = downloadRepository.watchPendingStarted().listen((_) {
      syncKeepAwake();
      onChange();
    });
  }

  void dispose() {
    scheduledDownloads.removeListener(_onScheduled);
    downloadRetryDue.removeListener(_onScheduled);
    downloadLive.removeListener(_report);
    unawaited(_progress?.cancel());
    _due?.cancel();
    _due = null;
    KeepAwake.release(KeepAwake.downloading);
  }

  void syncKeepAwake() {
    final keep =
        _going &&
        (settingsRepository.currentOrNull?.keepScreenOnWhileDownloading ??
            false);
    keep
        ? KeepAwake.hold(KeepAwake.downloading)
        : KeepAwake.release(KeepAwake.downloading);
  }

  void _onScheduled() {
    syncKeepAwake();
    final scheduled = scheduledDownloads.value;
    if (scheduled.isNotEmpty) {
      if (_seen.isEmpty) BackgroundWork.begin(BackgroundWorkKind.download);
      _seen.addAll(scheduled);
    }
    if (_seen.isEmpty) return;
    _due ??= Timer(const Duration(milliseconds: 500), () {
      _due = null;
      if (_going) return _report(force: true);
      _seen.clear();
      BackgroundWork.end(BackgroundWorkKind.download);
    });
  }

  void _report({bool force = false}) {
    final scheduled = scheduledDownloads.value;
    if (scheduled.isEmpty ||
        !BackgroundWork.isRunning(BackgroundWorkKind.download)) {
      return;
    }
    if (!force && !BackgroundWork.wantsReport) return;
    Download? current;
    for (final record in downloadRepository.getByIds([
      ...runningDownloads.value,
    ]).nonNulls) {
      if (current == null || downloadShare(record) > downloadShare(current)) {
        current = record;
      }
    }
    String? detail;
    if (current != null && BackgroundWork.showsDetail) {
      final chapter = current.chapter;
      if (!chapter.isLoaded) chapter.loadSync();
      final manga = chapter.value?.manga;
      if (manga != null && !manga.isLoaded) manga.loadSync();
      detail = [manga?.value?.name, chapter.value?.name].nonNulls.join(' - ');
    }
    BackgroundWork.report(
      BackgroundWorkKind.download,
      BackgroundWorkProgress(
        done: _seen.length - scheduled.length,
        total: _seen.length,
        current: current == null ? null : downloadShare(current),
        detail: detail,
      ),
    );
  }
}
