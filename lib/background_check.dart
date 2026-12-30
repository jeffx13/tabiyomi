import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/main_view/notification_actions.dart';
import 'package:mangayomi/title_memory.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/source_workers.dart';
import 'package:mangayomi/services/new_chapters/new_chapters.dart';
import 'package:mangayomi/services/new_chapters/notification_channel.dart';
import 'package:mangayomi/src/rust/frb_generated.dart';
import 'package:mangayomi/utils/log/logger.dart';

@pragma('vm:entry-point')
Future<void> backgroundCheck() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  const channel = NewChapterNotifications.channel;
  final stop = Completer<void>();
  channel.setMethodCallHandler((call) async {
    if (call.method == 'stop' && !stop.isCompleted) stop.complete();
  });
  var success = false;
  try {
    final request = await channel.invokeMethod<Object?>('request');
    await RustLib.init();
    await initializeDateFormatting();
    // Fails after a reboot until the first unlock, files are still locked
    isar = await StorageProvider().initDB(null);
    await loadTitleMemory();
    sourceWorkers.size = 1;
    final container = ProviderContainer(retry: (_, _) => null);
    try {
      await AppLogger.init(StorageProvider().getDefaultDirectory);
      if (request is Map && request['action'] != null) {
        downloadsPaused.value =
            settingsRepository.current.downloadQueuePaused ?? false;
        await runNotificationAction(container, request, stop: stop.future);
        if (request['action'] == 'download') {
          pauseDownloads(remember: false);
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      } else {
        await runRequestedRound(container, request, stop: stop.future);
      }
      success = true;
    } finally {
      container.dispose();
      await sourceWorkers.stop();
      await AppLogger.dispose();
      await dbWriteQueue.run(() => isar.close());
    }
  } catch (error, stack) {
    AppLogger.log(
      'Background check failed: $error\n$stack',
      logLevel: LogLevel.error,
    );
  } finally {
    await channel.invokeMethod<void>('done', success);
  }
}
