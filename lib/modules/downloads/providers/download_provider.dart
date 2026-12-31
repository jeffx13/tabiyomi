import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/downloads_part.dart';
import 'package:mangayomi/modules/downloads/providers/chapter_download.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/downloads/providers/episode_download.dart';
import 'package:mangayomi/modules/downloads/providers/manga_download.dart';
import 'package:mangayomi/modules/downloads/providers/novel_download.dart';
import 'package:mangayomi/modules/title/providers/export_metadata.dart';
import 'package:mangayomi/providers/downloads_state_provider.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/download_manager/download_failure.dart';
import 'package:mangayomi/services/download_manager/download_live.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_isolate_pool.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:mangayomi/services/download_manager/download_retry.dart';
import 'package:mangayomi/services/download_manager/m3u8/models/download.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shiori/shiori.dart' show ShioriToastAction;
part 'download_provider.g.dart';

Future<void> _askAnew(Ref ref, Chapter chapter) async {
  if (chapter.manga.value?.itemType != ItemType.manga) return;
  await ChapterCache().expire(chapter);
  ref.invalidate(getChapterPagesProvider(chapter: chapter));
}

@riverpod
Future<void> downloadChapter(
  Ref ref, {
  required Chapter chapter,
  bool? useWifi,
}) async {
  final keepAlive = ref.keepAlive();
  final container = ref.container;
  final offered = chapter.id!;
  // Paused just before its turn, enqueue would restart it
  if (isDownloadPausedAlone(offered)) {
    DownloadGate.instance.giveUp(offered);
    keepAlive.close();
    return;
  }
  // An old widget may still pass an id that has since been merged
  try {
    final current = await downloadRepository.enqueue(chapter);
    if (current?.id != offered) DownloadGate.instance.giveUp(offered);
    if (current == null ||
        !scheduleDownload(current.id!) &&
            !DownloadGate.instance.isHeld(current.id!)) {
      keepAlive.close();
      return;
    }
    chapter = current;
  } catch (_) {
    DownloadGate.instance.giveUp(offered);
    keepAlive.close();
    rethrow;
  }

  final sourceKey = chapterSourceKey(chapter);
  var acquired = false;
  var startAgain = false;
  var waitsForCheck = false;
  var triesAgain = false;
  bool onlyOnWifi() => useWifi ?? downloadsKeepToWifi(ref);
  Future<bool> held() => holdForConnection(
    onlyOnWifi(),
  ).then((wait) async => wait || await holdForLimits(container, chapter.id!));
  StreamSubscription<Object>? connection;
  ChapterDownload? download;
  try {
    final maxConcurrent = ref.read(allowConcurrentDownloadsStateProvider)
        ? ref.read(concurrentDownloadsStateProvider)
        : 1;
    DownloadIsolatePool.instance.grow(maxConcurrent);
    final delaySeconds = ref.read(downloadDelaySecondsStateProvider);
    if (downloadRepository.getById(chapter.id!)?.isDownload == true) return;
    if (await held()) {
      keepAlive.close();
      return;
    }
    await DownloadGate.instance.acquire(
      id: chapter.id!,
      sourceKey: sourceKey,
      maxConcurrent: maxConcurrent,
      delaySeconds: delaySeconds,
    );
    acquired = true;
    // Cancelled while waiting, don't recreate the deleted record
    if (isDownloadCancelled(chapter) ||
        isDownloadPausedFor(chapter.id) ||
        downloadRepository.getById(chapter.id!)?.isStartDownload != true) {
      keepAlive.close();
      return;
    }
    if (await held()) {
      keepAlive.close();
      return;
    }
    var offWifi = false;
    Future<void> stopOffWifi() async {
      offWifi = onlyOnWifi() && await connectionWait(true) == DownloadWait.wifi;
      if (offWifi) stopDownload(chapter.id);
    }

    connection = Connectivity().onConnectivityChanged.listen(
      (_) => stopOffWifi(),
      onError: (Object _) {},
    );
    ref.listen(onlyOnWifiStateProvider, (_, _) => stopOffWifi());

    final place = await DownloadPlace.of(ref, chapter);
    final manga = place.manga;
    bool shouldStop() =>
        offWifi ||
        isDownloadPausedFor(chapter.id) ||
        isDownloadCancelled(chapter);
    Future<bool> stopped() async =>
        isDownloadCancelled(chapter) ||
        isDownloadPausedFor(chapter.id) ||
        await holdForConnection(onlyOnWifi());
    download = switch (manga.itemType) {
      ItemType.manga => MangaDownload(
        ref,
        place,
        shouldStop: shouldStop,
        stopped: stopped,
      ),
      ItemType.anime => EpisodeDownload(
        ref,
        place,
        shouldStop: shouldStop,
        stopped: stopped,
      ),
      ItemType.novel => NovelDownload(
        ref,
        place,
        shouldStop: shouldStop,
        stopped: stopped,
      ),
    };
    await download.setProgress(DownloadProgress(0, 0, manga.itemType));

    await download.prepare().timeout(const Duration(seconds: 45));
    if (await stopped() || !await download.fetch()) {
      keepAlive.close();
      return;
    }
    // Not awaited, a slow cover mustn't hold the source's slot
    unawaited(
      fetchMissingMangaCover(
        manga: manga,
        directory: place.mangaDirectory,
        headers: place.headers,
      ),
    );
    keepAlive.close();
  } catch (e) {
    await download?.written.catchError((Object _) {});
    if (!isDownloadCancelled(chapter) &&
        !isDownloadPausedFor(chapter.id) &&
        !await holdForConnection(onlyOnWifi())) {
      final cause = downloadFailureCause(e);
      if (cause is DownloadCancelledException ||
          cause is DownloadsPausedException) {
        // The pause may have ended while this one was still stopping
        startAgain = true;
      } else if (tooManyRequests(e) case final limit?) {
        startAgain = true;
        AppLogger.log('[download] $sourceKey refuses for now: $cause');
        final (:until, :first) = DownloadGate.instance.rest(
          sourceKey,
          asked: limit.asked,
        );
        if (first && until.difference(DateTime.now()).inSeconds > 45) {
          tellOfRest(chapter.manga.value?.source ?? sourceKey, until);
        }
        await _askAnew(ref, chapter);
      } else if (isDiskFull(e)) {
        pauseDownloads(remember: false, storageFull: true);
        toastError(
          e,
          source: 'download',
          message: localizedMessage((l10n) => l10n.downloads_disk_full),
          actions: [
            ShioriToastAction(
              localizedMessage((l10n) => l10n.free_space),
              () => openDownloads(DownloadsPart.kept),
            ),
          ],
        );
      } else {
        recordError(e, source: 'download');
        if (checkOf(cause) case final check?) {
          waitsForCheck = true;
          siteChecks.waitFor(
            check,
            () => retryFailedDownloads(container, [chapter.id!]),
          );
        }
        await _askAnew(ref, chapter);
        triesAgain = await markDownloadFailed(
          chapter,
          reason: failureInWords(
            cause is SourceFailure || cause is TimeoutException
                ? cause
                : downloadFailureReason(e),
          ),
          again: (tries) =>
              chapter.locked == null ? tryAgainAfter(tries, e) : null,
        );
      }
    }
    keepAlive.close();
  } finally {
    await connection?.cancel();
    await download?.written.catchError((Object _) {});
    if (!acquired) DownloadGate.instance.giveUp(chapter.id!);
    if (acquired) {
      DownloadGate.instance.release(sourceKey);
      final record = downloadRepository.getById(chapter.id!);
      if (record?.isDownload == true) {
        DownloadGate.instance.succeeded(sourceKey);
        downloadRound.succeeded(chapter.id!, chapter.mangaId);
        await DownloadQueueOrder.forget({chapter.id!});
      } else if (triesAgain) {
        scheduleTries(container);
      } else if ((record?.failed ?? 0) > 0 && !waitsForCheck) {
        downloadRound.failed(chapter.id!);
      }
    }
    startAgain |=
        isDownloadCancelled(chapter) &&
        downloadRepository.getById(chapter.id!)?.isStartDownload == true;
    final despitePause =
        downloadsPaused.value && !isDownloadPausedFor(chapter.id);
    unscheduleDownload(chapter.id);
    forgetDownloadProgress(chapter.id!);
    unawaited(settleDownloadRound(container));
    keepAlive.close();
    if (startAgain) {
      if (despitePause) startDespitePause(chapter.id!);
      restartQueue(container);
    }
  }
}
