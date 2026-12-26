import 'package:mangayomi/modules/lookup/own_dictionaries.dart';
import 'package:mangayomi/services/releases/airing_store.dart';
import 'package:mangayomi/services/http/webview_server.dart';

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/main_view/startup_error_app.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/providers/launch_queue.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/services/crash_report.dart';
import 'package:mangayomi/services/discord_rpc.dart';
import 'package:mangayomi/services/download_manager/delete_after_reading.dart';
import 'package:mangayomi/services/download_manager/video_choice.dart';
import 'package:mangayomi/services/downloads_by_title.dart';
import 'package:mangayomi/services/get_chapter_pages.dart'
    show setAsideArchivePages;
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/new_chapters/notification_channel.dart';
import 'package:mangayomi/src/rust/frb_generated.dart';
import 'package:mangayomi/utils/client_id.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/provider_error_observer.dart';
import 'package:mangayomi/utils/tv_keys.dart';
import 'package:mangayomi/utils/url_protocol/windows_protocol.dart';
import 'package:mangayomi/utils/window_geometry.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:mangayomi/services/book_voice/book_voice.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

final _done = <Future<void> Function()>{};

Future<void> _once(Future<void> Function() step) async {
  if (_done.contains(step)) return;
  await step();
  _done.add(step);
}

Future<void> _loadRust() async {
  // Opening can block for 150 ms, iOS already loads it at launch
  if (isWindows || isAndroid || isLinux) {
    await Isolate.run(RustLib.init);
  }
  await RustLib.init();
}

Future<void> _openWindow() async {
  await windowManager.ensureInitialized();
  await WindowGeometryStore.restore();
}

Future<void> _loadSeriesPicks() async {
  try {
    final support = await getApplicationSupportDirectory();
    await SeriesPicks.load(File(p.join(support.path, 'series_picks.json')));
    BookVoice.instance.directory = Directory(
      p.join(support.path, 'book_voice'),
    );
    mangaRepository.onDeleted = BookVoice.instance.forget;
    pickedQualityOf = (id) => SeriesPicks.ofSource(id).quality;
    watchedAudioOf = (id, tracks) =>
        pickedSourceAudio(tracks, SeriesPicks.of(id).audio);
    startingAudioOf = (id, tracks) => startingSourceAudio(
      tracks,
      SeriesPicks.of(id).audio,
      settingsRepository.current.audioPreferredLanguages ?? '',
    );
    airingStore
      ..pickOf = ((id) => SeriesPicks.of(id).show)
      ..foundOf = ((id) => SeriesPicks.of(id).foundShow)
      ..keepFound = (id, show) => SeriesPicks.of(id).foundShow = show;
  } catch (error, stack) {
    recordError(error, stack: stack, source: 'series_picks');
  }
}

Future<void> _openDatabase() async {
  // Let a background round finish writing first
  await NewChapterNotifications.idle();
  await initIsTv();
  if (isTv) watchTvOk();
  final megabytes = isTv ? 64 : (isMobile ? 128 : 256);
  PaintingBinding.instance.imageCache.maximumSizeBytes = megabytes << 20;
  isar = await StorageProvider().initDB(null, inspector: kDebugMode);
}

Future<void> startApp(Widget app) async {
  try {
    MediaKit.ensureInitialized();
    unawaited(setAsideArchivePages());
    await Future.wait(
      [
        _openDatabase,
        _loadRust,
        if (!isMobile) _openWindow,
        _loadSeriesPicks,
      ].map(_once),
    );
  } catch (e, st) {
    AppLogger.log('Startup failed: $e\n$st', logLevel: LogLevel.error);
    CrashReports.record(source: 'startup', error: e, stack: st);
    runApp(StartupErrorApp(error: e.toString(), onRetry: () => startApp(app)));
    return;
  }
  try {
    final support = await getApplicationSupportDirectory();
    PendingDownloadDeletions.load(
      File(p.join(support.path, 'pending_deletions.json')),
    );
    unawaited(PendingDownloadDeletions.flush());
    unawaited(
      DownloadRemoval.resume(
        File(p.join(support.path, 'pending_removals.json')),
      ),
    );
  } catch (error, stack) {
    recordError(error, stack: stack, source: 'pending_deletions');
  }
  runApp(
    ProviderScope(
      observers: [ProviderErrorObserver()],
      retry: (retryCount, error) => null,
      child: app,
    ),
  );
  unawaited(_postLaunchInit());
}

Future<void> _postLaunchInit() async {
  await launchStep('logger', AppLogger.init);
  if (isWindows && kReleaseMode) {
    unawaited(
      launchStep('links', () {
        registerProtocolHandler('tabiyomi');
        registerProtocolHandler('mangayomi', ifFree: true);
        registerProtocolHandler('mangayomi-sync', ifFree: true);
      }),
    );
  }
  unawaited(launchStep('client ids', backfillMissingClientIds));
  unawaited(launchStep('own dictionaries', ownDictionaries.load));
  if (isDesktop && !kDebugMode) {
    unawaited(
      launchStep('discord', () async {
        discordRpc = DiscordRPC(applicationId: "1395040506677039157");
        await discordRpc?.initialize();
      }),
    );
  }
  unawaited(launchStep('web view server', webviewServer));
  // Windows COM needs the window's message loop running first
  if (isWindows) {
    unawaited(
      launchStep('web view', () async {
        if (await WebViewEnvironment.getAvailableVersion() == null) return;
        final document = await getApplicationDocumentsDirectory();
        webViewEnvironment = await WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(
            userDataFolder: p.join(document.path, 'flutter_inappwebview'),
          ),
        );
      }),
    );
  }
}
