import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/repositories/restore_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/browse/sourceless/missing_sources.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_decoder.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_format.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_secrets.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/pre_import_backup.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/restore.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/restore_questions.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/rollback_last_change_tile.dart';
import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/modules/more/widgets/dialog_actions.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/local_books/local_folder_edits.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:shiori/shiori.dart';

Future<bool> performRestore(BuildContext context, WidgetRef ref) async {
  try {
    final file = await FilePicker.pickFile(
      linuxOptions: const LinuxOptions(lockParentWindow: true),
    );
    if (file?.path == null || !context.mounted) return false;
    return await restoreBackupFile(context, ref, file!.path!);
  } catch (e, s) {
    toastError(e, stack: s, source: 'restore');
    return false;
  }
}

Future<bool> restoreBackupFile(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  try {
    var backupType = BackupType.unknown;
    try {
      backupType = peekBackupType(path);
    } on ArchiveException catch (_) {}
    switch (backupType) {
      case BackupType.mangayomi:
        return await _restoreMangayomi(context, ref, path);
      case BackupType.kotatsu:
        return await _restore(context, ref, path);
      case BackupType.mihon:
      case BackupType.aniyomi:
      case BackupType.neko:
        final preview = await previewTachiBkImport(path);
        if (preview == null || !context.mounted) return false;
        return await _restore(
          context,
          ref,
          path,
          preview: preview,
          kinds: preview.kinds,
        );
      case BackupType.unknown:
        botToast(
          isCutShort(path)
              ? context.l10n.backup_damaged
              : context.l10n.backup_unrecognized,
        );
        return false;
    }
  } catch (e, s) {
    toastError(e, stack: s, source: 'restore');
    return false;
  }
}

Future<bool> _restoreMangayomi(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  final Map<String, dynamic> backup;
  try {
    backup = await decodeMangayomiBackup(path, context);
  } on RestoreCancelled {
    return false;
  } catch (e, s) {
    recordError(e, stack: s, source: 'restore_decode', level: LogLevel.warning);
    if (context.mounted) {
      botToast(
        context.l10n.restore_failed(errorToastMessage(e, maxLength: 120)),
        tone: ShioriToastTone.error,
        second: 6,
      );
    }
    return false;
  }
  if (!context.mounted) return false;
  var secrets = BackupSecrets.takeFrom(backup);
  final preview = previewMangayomiBackup(backup);

  if (!secrets.isEmpty) {
    final device = await BackupSecrets.onThisDevice();
    if (!context.mounted) return false;
    final overwrite = await confirmSecrets(context, preview, secrets, device);
    if (overwrite == null || !context.mounted) return false;
    if (!overwrite) secrets = secrets.missingFrom(device);
  }
  return _restore(
    context,
    ref,
    path,
    preview: preview,
    backup: backup,
    secrets: secrets,
  );
}

Future<bool> _restore(
  BuildContext context,
  WidgetRef ref,
  String path, {
  TachiBkImportPreview? preview,
  Set<ItemType>? kinds,
  Map<String, dynamic>? backup,
  BackupSecrets? secrets,
}) async {
  String? safetyBackupPath;
  final restores = restoreRepository.done;
  try {
    final l10n = context.l10n;
    final emptyLibrary = await nothingToLose();
    if (!context.mounted) return false;
    final holdsSecrets = secrets != null && !secrets.isEmpty;
    final keysAlone = holdsSecrets && !backup!.values.any((v) => v is List);
    final holdsLibrary = backup == null || backup['manga'] != null;

    var keepExisting = false;
    var categoryDecisions = const <String, bool>{};
    var sourceDecisions = const <String, int>{};
    if (preview == null) {
      if (!emptyLibrary) {
        final confirmed = await confirmKotatsuRestore(context);
        if (confirmed != true || !context.mounted) return false;
      }
    } else {
      final mode = emptyLibrary
          ? false
          : keysAlone || (kinds?.isEmpty ?? false)
          ? true
          : await chooseImportMode(context, kinds: kinds);
      if (mode == null || !context.mounted) return false;
      keepExisting = mode;

      if (keepExisting && preview.conflictingCategories.isNotEmpty) {
        final decisions = await resolveCategoryConflicts(
          context,
          preview.conflictingCategories,
        );
        if (decisions == null || !context.mounted) return false;
        categoryDecisions = decisions;
      }

      final unmatched = !keepExisting && backup?['extensions'] != null
          ? const <String, ItemType>{}
          : preview.unmatchedSourceNames;
      if (unmatched.values.any((t) => installedSourcesFor(t).isNotEmpty)) {
        final decisions = await resolveSourceConflicts(context, unmatched);
        if (decisions == null || !context.mounted) return false;
        sourceDecisions = decisions;
        preview = backup != null
            ? previewMangayomiBackup(backup, sourceDecisions: decisions)
            : await previewTachiBkImport(path, sourceDecisions: decisions) ??
                  preview;
        if (!context.mounted) return false;
      }

      if (!emptyLibrary && !keysAlone && (keepExisting || holdsLibrary)) {
        final proceed = keepExisting
            ? await confirmImportSummary(context, preview)
            : await confirmReplaceSummary(context, preview, kinds: kinds);
        if (proceed != true || !context.mounted) return false;
      }
    }

    bool? syncAfterRestore;
    final sync = ref.read(synchingProvider(syncId: 1));
    if (sync.isConnected && !keysAlone) {
      syncAfterRestore = await confirmSyncAfterRestore(
        context,
        syncOn: sync.syncOn,
        replace: !keepExisting,
      );
      if (!context.mounted) return false;
    }

    final resultDescription = keysAlone
        ? l10n.backup_keys_and_sign_ins
        : preview == null || !holdsLibrary
        ? l10n.backup_restored
        : keepExisting || emptyLibrary
        ? _added(l10n, preview)
        : kinds != null
        ? l10n.replace_result_message_kinds(
            kindsChoice(kinds),
            preview.newSeriesCount + preview.updatedSeriesCount,
          )
        : l10n.replace_result_message(
            preview.newSeriesCount + preview.updatedSeriesCount,
          );

    final container = ProviderScope.containerOf(context, listen: false);
    final restored = await restoreWithCopy(
      context,
      take: () async =>
          safetyBackupPath = await takeLibrarySafetyCopy(resultDescription),
      restore: (context, copy) => container.read(
        doRestoreProvider(
          path: path,
          context: context,
          merge: keepExisting,
          categoryDecisions: categoryDecisions,
          sourceDecisions: sourceDecisions,
          decodedMangayomiBackup: backup,
          secrets: secrets,
          syncAfterRestore: syncAfterRestore,
          safetyCopy: backup == null ? null : copy,
        ).future,
      ),
    );
    if (!restored) return false;
    if (!context.mounted) return true;
    ref.invalidate(lastLibrarySnapshotProvider);
    await WidgetsBinding.instance.endOfFrame;
    if (!context.mounted) return true;

    final back =
        !keysAlone &&
            (emptyLibrary ||
                (preview != null && !keepExisting && kinds == null))
        ? titlesInWords(context.l10n, mangaRepository.getFavorites())
        : null;
    final rollBack = safetyBackupPath;
    var rolledBack = false;
    await offerMissingSources(
      context,
      came: CameBack(
        title: back != null && holdsLibrary
            ? context.l10n.missing_sources_title
            : context.l10n.backup_restored,
        summary: holdsLibrary
            ? back ?? (preview == null || keysAlone ? null : resultDescription)
            : null,
        details: [
          if (holdsSecrets) cameAlong(context.l10n, secrets),
          if (preview != null && preview.missingLocalFolders.isNotEmpty)
            context.l10n.restore_preview_local_folders(
              preview.localBooks,
              preview.missingLocalFolders.join(', '),
            ),
        ],
        byHand: holdsSecrets ? context.l10n.backup_by_hand : null,
        sources: !keysAlone,
        rollBack: rollBack == null
            ? null
            : () async {
                final page = context.mounted
                    ? context
                    : navigatorKey.currentContext;
                if (page != null) {
                  rolledBack = await offerLibraryRollback(page, rollBack);
                }
              },
      ),
    );
    return !rolledBack;
  } catch (e, s) {
    toastError(e, stack: s, source: 'restore');
    final copy = safetyBackupPath;
    if (copy == null) return false;
    if (restoreRepository.done == restores) {
      await removeLibrarySnapshot(copy);
    } else if (context.mounted) {
      await offerLibraryRollback(context, copy);
    }
    return false;
  }
}

String _added(AppLocalizations l10n, TachiBkImportPreview preview) {
  final said = [
    if (preview.newSeriesCount > 0 || preview.newChapterCount > 0)
      l10n.import_added(preview.newSeriesCount, preview.newChapterCount),
    if (preview.updatedSeriesCount > 0)
      l10n.import_updated(preview.updatedSeriesCount),
  ];
  return said.isEmpty ? l10n.backup_restored : said.join(' ');
}
