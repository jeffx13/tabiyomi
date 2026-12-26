import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/services/backup_password_storage.dart';
import 'package:shiori/shiori.dart';

import 'dart:async';

import 'package:archive/archive_io.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/services/background_work/background_work.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_decoder.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/backup_encryption_password_dialog.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_format.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_secrets.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/kotatsu_restore_service.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/mangayomi_restore_service.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/sign_ins_change.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/tachiyomi_restore_service.dart';
import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/read_aloud.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/listening_memory.dart';
import 'package:mangayomi/services/local_books/file_scanner.dart';
import 'package:mangayomi/services/sync/sync_failure_text.dart';
import 'package:mangayomi/services/sync_server.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/plays_on.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'restore.g.dart';

@riverpod
Future<void> doRestore(
  Ref ref, {
  required String path,
  required BuildContext context,
  bool merge = false,
  Map<String, bool> categoryDecisions = const {},
  Map<String, int> sourceDecisions = const {},
  Map<String, dynamic>? decodedMangayomiBackup,
  BackupSecrets? secrets,
  bool? syncAfterRestore,
  String? safetyCopy,
  bool rollsBack = false,
}) async {
  final keepAliveLink = ref.keepAlive();
  final l10n = l10nLocalizations(context);
  final page = pageOr(context);
  // Riverpod forbids changes during init, a longer delay unmounts us
  await Future<void>.value();
  // Playback holds ids the restore may give to other rows
  playsOn.value?.end();
  if (ref.read(readAloudProvider) != null) {
    unawaited(NovelTtsService.instance.stop());
  }
  ref.read(listeningMemoryProvider.notifier)
    ..keepLast(null)
    ..keepSlept(null);
  // A sync racing the restore would pull the old state back
  ref.read(restoreSyncGuardProvider.notifier).start();
  BackgroundWork.begin(BackgroundWorkKind.restore);
  final awake = Object();
  KeepAwake.hold(awake);
  var uploadStarted = false;
  InputFileStream? zip;
  try {
    // Zip file names are never encrypted, so no password is needed here
    zip = InputFileStream(path);
    final archive = ZipDecoder().decodeStream(zip);
    final backupType = checkBackupType(path, archive);
    switch (backupType) {
      case BackupType.mangayomi:
        final signIns = rollsBack ? await SignInsChange.of(path) : null;
        final backup =
            decodedMangayomiBackup ??
            await decodeMangayomiBackup(
              path,
              page(),
              password: signIns?.earlierPassword,
            );
        final carried = secrets ?? BackupSecrets.takeFrom(backup);
        await MangayomiRestoreService.restore(
          ref,
          backup,
          merge: merge,
          categoryDecisions: categoryDecisions,
          sourceDecisions: sourceDecisions,
        );
        Future<void> bringSignIns() async {
          final kept = await carried.apply();
          if (!kept && l10n != null) {
            botToast(l10n.backup_keys_not_saved, second: 5);
          }
          final password = carried.backupPassword;
          if (password != null &&
              (!merge || await BackupPasswordStorage.get() == null)) {
            await persistResolvedPassword(password, page());
          }
          await signIns?.undo();
        }

        await (safetyCopy == null
            ? bringSignIns()
            : SignInsChange.record(safetyCopy, bringSignIns));
        break;
      case BackupType.kotatsu:
        await KotatsuRestoreService.restore(ref, archive);
        break;
      case BackupType.mihon:
      case BackupType.aniyomi:
      case BackupType.neko:
        await TachiyomiRestoreService.restore(
          ref,
          path,
          backupType,
          merge: merge,
          categoryDecisions: categoryDecisions,
          sourceDecisions: sourceDecisions,
        );
        break;
      default:
    }
    if (backupType != BackupType.unknown) {
      unawaited(ref.read(localScanProvider)());
      if (syncAfterRestore == true && l10n != null) {
        // Must come first, startSync below is also the connection check
        await ref.read(synchingProvider(syncId: 1).notifier).setSyncOn(true);
        uploadStarted = true;
        unawaited(
          _uploadToSyncServerIfConnected(
            ref,
            l10n,
            keepAliveLink.close,
            // Don't force Mihon or Kotatsu backups, they'd overwrite newer rows
            forceUpload: !merge && backupType == BackupType.mangayomi,
          ),
        );
      }
    } else if (l10n != null) {
      botToast(l10n.backup_unrecognized, second: 5);
    }
  } finally {
    // Close last, reading an entry reopens the stream
    zip?.closeSync();
    KeepAwake.release(awake);
    BackgroundWork.end(BackgroundWorkKind.restore);
    if (!uploadStarted) {
      ref.read(restoreSyncGuardProvider.notifier).finish();
      // Close later, or the provider dies before the caller gets the result
      Timer.run(keepAliveLink.close);
    }
  }
}

Future<void> _uploadToSyncServerIfConnected(
  Ref ref,
  AppLocalizations l10n,
  void Function() releaseKeepAlive, {
  required bool forceUpload,
}) async {
  void failed(String reason) => botToast(
    l10n.restore_sync_push_failed(reason),
    tone: ShioriToastTone.warning,
    second: 8,
  );
  try {
    if (!ref.read(synchingProvider(syncId: 1)).isConnected) return;
    // Wait for it, a later sync would leave the old restored rows here
    if (forceUpload) {
      await ref
          .read(synchingProvider(syncId: 1).notifier)
          .sendAllNext(restoredAt: DateTime.now().millisecondsSinceEpoch);
    }
    botToast(l10n.restore_sync_uploading);
    final success = await ref
        .read(syncServerProvider(syncId: 1).notifier)
        .startSync(l10n, true, bypassRestoreGuard: true);
    if (success) {
      botToast(l10n.restore_sync_upload_success);
    } else if (syncFailureText(l10n, ref.read(synchingProvider(syncId: 1)))
        case final reason?) {
      failed(reason);
    }
  } catch (e, s) {
    recordError(e, stack: s, source: 'restore_sync_upload');
    failed(errorToastMessage(e, maxLength: 120));
  } finally {
    ref.read(restoreSyncGuardProvider.notifier).finish();
    releaseKeepAlive();
  }
}
