import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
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
import 'package:mangayomi/services/download_manager/m3u8/models/download.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shiori/shiori.dart' show ShioriToastAction;
part 'download_provider.g.dart';

@riverpod
Future<void> downloadChapter(
  Ref ref, {
  required Chapter chapter,
  bool? useWifi,
}) async {
  final keepAlive = ref.keepAlive();
  final container = ref.container;
  final offered = chapter.id!;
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
  bool onlyOnWifi() => useWifi ?? ref.read(onlyOnWifiStateProvider) ?? false;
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
    if (isDownloadCancelled(chapter) || isDownloadPausedFor(chapter.id)) {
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

    await download.prepare().timeout(
      const Duration(seconds: 45),
      onTimeout: () =>
          throw localizedMessage((l10n) => l10n.download_source_timeout),
    );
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
      } else if (isDiskFull(e)) {
        pauseDownloads(remember: false, storageFull: true);
        toastError(
          e,
          source: 'download',
          message: localizedMessage((l10n) => l10n.downloads_disk_full),
          actions: [
            ShioriToastAction(
              localizedMessage((l10n) => l10n.free_space),
              () => AppNavigator.push('/downloadQueue'),
            ),
          ],
        );
      } else {
        final reason = failureInWords(
          cause is SourceFailure ? cause : downloadFailureReason(e),
        );
        if (checkOf(cause) case final check?) {
          waitsForCheck = true;
          recordError(e, source: 'download');
          siteChecks.waitFor(
            check,
            () => retryFailedDownloads(container, [chapter.id!]),
          );
        } else if (downloadRound.isRetry(chapter.id!)) {
          recordError(e, source: 'download');
        } else {
          toastError(
            e,
            source: 'download',
            message: localizedMessage(
              (l10n) => l10n.download_failed_for(
                nameOfChapter(chapter, chapter.manga.value, l10n),
                reason,
              ),
            ),
          );
        }
        if (chapter.manga.value?.itemType == ItemType.manga) {
          await ChapterCache().expire(chapter);
          ref.invalidate(getChapterPagesProvider(chapter: chapter));
        }
        await markDownloadFailed(chapter, reason: reason);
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
        downloadRound.succeeded(chapter.id!);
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
