import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/services/http/webview_server.dart';
import 'package:mangayomi/services/sync_host/sync_host_controller.dart';

import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/modules/library/widgets/library_update_runner.dart';
import 'package:mangayomi/modules/app_links/deep_links.dart';
import 'package:mangayomi/modules/app_links/open_files.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/book_reader/book_server.dart';
import 'package:mangayomi/modules/book_reader/paragraph_translations.dart';
import 'package:mangayomi/modules/lookup/late_meanings.dart';
import 'package:mangayomi/modules/main_view/app_background_work.dart';
import 'package:mangayomi/modules/main_view/app_frame.dart';
import 'package:mangayomi/modules/main_view/app_scroll_behavior.dart';
import 'package:mangayomi/modules/main_view/controllers/main_screen_lifecycle_mixin.dart';
import 'package:mangayomi/modules/player/mpv_config.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/launch_queue.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/providers/security_state_provider.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/providers/tracker_sync.dart';
import 'package:mangayomi/providers/theme_mode_state_provider.dart';
import 'package:mangayomi/providers/theme_provider.dart';
import 'package:mangayomi/providers/track_state_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/backup_exclusion.dart';
import 'package:mangayomi/services/crash_native.dart';
import 'package:mangayomi/services/crash_report.dart';
import 'package:mangayomi/services/discord_rpc.dart';
import 'package:mangayomi/services/get_chapter_pages.dart'
    show clearArchivePages;
import 'package:mangayomi/services/library_updater.dart';
import 'package:mangayomi/services/local_books/file_scanner.dart';
import 'package:mangayomi/services/local_books/opened_files.dart';
import 'package:mangayomi/services/m_extension_server.dart';
import 'package:mangayomi/services/new_chapters/new_chapters.dart';
import 'package:mangayomi/services/secure_screen.dart';
import 'package:mangayomi/services/sync_server.dart';
import 'package:mangayomi/services/torrent_server.dart';
import 'package:mangayomi/startup.dart';
import 'package:mangayomi/utils/app_identity.dart';
import 'package:mangayomi/utils/app_lock.dart';
import 'package:mangayomi/utils/desktop_window.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/rotation_lock.dart';
import 'package:mangayomi/utils/window_geometry.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

export 'package:mangayomi/background_check.dart' show backgroundCheck;

var _arguments = const <String>[];

void main(List<String> args) async {
  _arguments = args;
  await runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      RotationLock.start();

      FlutterError.onError = (FlutterErrorDetails details) {
        FlutterError.presentError(details);
        AppLogger.log(
          'FlutterError: ${details.exceptionAsString()}\n${details.stack}',
          logLevel: LogLevel.error,
        );
        CrashReports.record(
          source: 'FlutterError',
          error: details.exceptionAsString(),
          stack: details.stack,
        );
      };

      PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        AppLogger.log(
          'PlatformDispatcher error: $error\n$stack',
          logLevel: LogLevel.error,
        );
        CrashReports.record(
          source: 'PlatformDispatcher',
          error: error,
          stack: stack,
        );
        return true;
      };

      final storage = StorageProvider();
      unawaited(
        storage
            .getDefaultDirectory()
            .then((directory) async {
              await CrashReports.init(directory);
              // Must run after CrashReports records the last native crash
              await NativeCrashHandler.init(directory);
            })
            .catchError((_) {}),
      );
      if (isAndroid) FlutterForegroundTask.initCommunicationPort();
      await startApp(const MyApp());
    },
    (Object error, StackTrace stack) {
      AppLogger.log(
        'runZonedGuarded error: $error\n$stack',
        logLevel: LogLevel.error,
      );
      CrashReports.record(
        source: 'runZonedGuarded',
        error: error,
        stack: stack,
      );
    },
  );
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> with WidgetsBindingObserver {
  late final VoidCallback _leaveWindow;
  late final DeepLinks _deepLinks;
  late final AppBackgroundWork _work;
  StreamSubscription<void>? _lateMeanings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _leaveWindow = DesktopWindow.app.listen(
      onChanged: WindowGeometryStore.scheduleSave,
      onClose: _onWindowClose,
    );
    initializeDateFormatting();
    for (final locale in AppLocalizations.supportedLocales) {
      DateFormat.useNativeDigitsByDefaultFor(locale.languageCode, false);
    }
    ref.listenManual(
      secureScreenOnProvider,
      (_, secure) => SecureScreen.apply(secure),
      fireImmediately: true,
    );
    _work = AppBackgroundWork(ProviderScope.containerOf(context, listen: false))
      ..start();
    _deepLinks = DeepLinks(ref)..listen();
    unawaited(_deepLinks.reopenReading());
    ref.listenManual(
      l10nLocaleStateProvider,
      (_, locale) => DeepLinks.offerContinue(
        lookupAppLocalizations(
          basicLocaleListResolution([
            locale,
          ], AppLocalizations.supportedLocales),
        ).continue_reading,
      ),
      fireImmediately: true,
    );
    OpenedFiles.listen(_open);
    if (isDesktop) _open(filesAmong(_arguments));
    if (ref.read(useMpvConfigStateProvider)) unawaited(setupMpvConfig());

    _queueLaunch();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      MExtensionServerPlatform(ref).startServer();
    });
  }

  void _open(List<OpenedFile> files) {
    if (files.isEmpty) return;
    _deepLinks.leadElsewhere();
    unawaited(openFiles(ref, files, beforeRestore: _deepLinks.leaveReading));
  }

  void _queueLaunch() {
    final queue = ref.read(launchQueueProvider);
    void add(String source, FutureOr<void> Function() step) =>
        queue.add(source, () {
          if (mounted) return step();
        });
    add('start', () => Future<void>.delayed(const Duration(seconds: 2)));
    add('local folders', _scanLocalFolders);
    add('sync', () => syncIfIdle(ref));
    add('downloads', _work.startDownloads);
    add('library update', _autoUpdateLibrary);
    add('trackers', () => refreshTrackers(ref, mounted: () => mounted));
    add('reader leftovers', clearArchivePages);
    add('torrent leftovers', MTorrentServer().sweepLeftovers);
    add('backup exclusion', excludeDownloadsFromBackup);
    add('late meanings', () {
      _lateMeanings = LateMeanings(() => ref.read(bookReaderOptionsProvider))
          .watch();
    });
    add(
      'translations',
      () async => deleteStrayTranslations(
        await getApplicationSupportDirectory(),
        (id) => mangaRepository.findById(id) != null,
      ),
    );
  }

  DateTime? _backgroundedAt;

  Future<void> _scanLocalFolders() => ref.read(localScanProvider)();

  bool _obscured = false;

  DateTime _lookedAt = DateTime(0);

  Future<void> _autoUpdateLibrary() async {
    _lookedAt = DateTime.now();
    final container = ProviderScope.containerOf(context, listen: false);
    final result = await ref
        .read(libraryUpdateProvider.notifier)
        .autoUpdateIfDue(
          onCheck: updateAfterCheck(container),
          onLateDownloads: _work.runDownloads,
        );
    final queued =
        result?.queued ??
        await lookForDue(
          container,
          links: await Connectivity().checkConnectivity(),
        );
    if (!mounted || queued == 0) return;
    _work.runDownloads();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // iOS takes the app switcher snapshot as the app goes inactive
    if (isIOS) {
      final obscured = state != AppLifecycleState.resumed;
      if (obscured != _obscured) setState(() => _obscured = obscured);
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (isLinux) {
        return;
      }
      if (_backgroundedAt == null) unawaited(syncIfIdle(ref));
      // Stop before iOS suspends the app, or downloads and updates fail
      if (isIOS) _work.leave();
      unawaited(syncNewChapterBadge());
      _backgroundedAt ??= DateTime.now();
      final lockEnabled = ref.read(appLockEnabledStateProvider);
      if (lockEnabled && ref.read(appLockDelayStateProvider) == 0) {
        ref.read(appUnlockedStateProvider.notifier).lock();
      }
    } else if (state == AppLifecycleState.resumed) {
      final wasAway = _backgroundedAt != null;
      _work.comeBack();
      if (ref.read(appLockEnabledStateProvider) &&
          shouldLockOnResume(
            delayMinutes: ref.read(appLockDelayStateProvider),
            backgroundedAt: _backgroundedAt,
            now: DateTime.now(),
          )) {
        ref.read(appUnlockedStateProvider.notifier).lock();
      }
      _backgroundedAt = null;
      if (wasAway ||
          DateTime.now().difference(_lookedAt) > const Duration(minutes: 10)) {
        unawaited(_autoUpdateLibrary());
      }
      unawaited(wasAway ? syncIfIdle(ref) : autoSyncIfDue(ref));
      if (wasAway) {
        if (isIOS) {
          // iOS may have closed their sockets in the background
          for (final keep in [
            keepWebviewServer,
            HlsProxyService.instance.keepServing,
            BookServer.keepServing,
          ]) {
            unawaited(launchStep('local server', keep));
          }
          unawaited(
            ref.read(syncHostControllerProvider.notifier).listenAgain(),
          );
        }
        unawaited(_scanLocalFolders());
        checkUpdatesAfterAway(ref);
        unawaited(ref.read(trackerSyncProvider.notifier).retryPending());
      }
      _deepLinks.continueIfAsked();
    }
  }

  @override
  Widget build(BuildContext context) {
    final followSystem = ref.watch(followSystemThemeStateProvider);
    final forcedDark = ref.watch(themeModeStateProvider);
    final themeMode = followSystem
        ? ThemeMode.system
        : (forcedDark ? ThemeMode.dark : ThemeMode.light);
    final locale = ref.watch(l10nLocaleStateProvider);
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      theme: ref.watch(lightThemeProvider),
      darkTheme: ref.watch(darkThemeProvider),
      themeMode: themeMode,
      debugShowCheckedModeBanner: false,
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) {
        final frame = AppFrame(
          router: router,
          obscured: _obscured,
          onUnlocked: () {
            unawaited(syncIfIdle(ref));
            unawaited(_autoUpdateLibrary());
            _deepLinks.continueIfAsked();
          },
          child: child,
        );
        if (!isDesktop) return frame;
        return DropTarget(
          onDragDone: (drop) =>
              _open(filesAmong([for (final file in drop.files) file.path])),
          child: frame,
        );
      },
      routeInformationParser: router.routeInformationParser,
      routerDelegate: router.routerDelegate,
      routeInformationProvider: router.routeInformationProvider,
      title: appName,
      scrollBehavior: const AppScrollBehavior(),
    );
  }

  @override
  void dispose() {
    _work.dispose();
    unawaited(_lateMeanings?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    _leaveWindow();
    if (!isMobile) unawaited(WindowGeometryStore.save());
    MExtensionServerPlatform(ref).stopServer();
    _deepLinks.dispose();
    discordRpc?.destroy();
    stopwebviewServer();
    AppLogger.dispose();
    super.dispose();
  }

  Future<void> _onWindowClose() async {
    await WindowGeometryStore.save();
    // media-kit causes a libepoxy error on close
    if (isLinux) exit(0);
  }
}
