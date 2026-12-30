import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/opened_videos.dart';
import 'package:mangayomi/eval/lnreader/preferences.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mangayomi/modules/more/data_and_storage/providers/auto_backup.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_compression.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_lock.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_secrets.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/source_accounts.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/more/widgets/dialog_actions.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/custom_button_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_preference_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';
import 'package:mangayomi/services/automatic_backups.dart';
import 'package:mangayomi/services/backup_password_storage.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/localized_message.dart';

import 'package:mangayomi/utils/share.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shiori/shiori.dart';

List<String> autoBackupsToPrune(
  Iterable<String> fileNames, {
  int keep = 5,
  int days = 7,
}) {
  final auto = [
    for (final name in fileNames)
      if (autoBackupStamp(name) != null && name.endsWith('.backup')) name,
  ]..sort((a, b) => autoBackupStamp(a)!.compareTo(autoBackupStamp(b)!));
  String day(String name) => autoBackupStamp(name)!.substring(0, 10);
  final kept = {...auto.skip(auto.length > keep ? auto.length - keep : 0)};
  if (auto.isNotEmpty) {
    final latest = DateTime.tryParse(day(auto.last));
    final newestOfDay = <String, String>{};
    for (final name in auto) {
      final date = DateTime.tryParse(day(name));
      if (latest == null ||
          date == null ||
          latest.difference(date).inDays < days) {
        newestOfDay[day(name)] = name;
      }
    }
    kept.addAll(newestOfDay.values);
  }
  return [
    for (final name in auto)
      if (!kept.contains(name)) name,
    for (final name in fileNames)
      if ((name.startsWith('tabiyomi_') || name.startsWith('mangayomi_')) &&
          (name.endsWith('.backup.db') || name.endsWith('.backup.tmp')))
        name,
  ];
}

/// Don't pass the password to a provider, errors print provider args
Future<void> createBackup(
  ProviderContainer container, {
  required String path,
  required BuildContext? context,
  bool scheduled = false,
  bool signIns = false,
  String? password,
  bool closes = true,
}) async {
  final compression = container.read(backupCompressionLevelProvider);
  final compressionLevel = compression.clamp(0, 9).toInt();
  try {
    final hideBusy = scheduled || context == null
        ? null
        : showBusyDialog(context, context.l10n.backup_creating);
    final String zipPath;
    try {
      zipPath = await writeMangayomiBackupZip(
        directory: path,
        compressionLevel: compressionLevel,
        scheduled: scheduled,
        signIns: signIns,
        password: password,
      );
    } finally {
      hideBusy?.call();
    }
    if (scheduled) {
      final names = [
        await for (final entity in Directory(path).list())
          if (entity is File) p.basename(entity.path),
      ];
      for (final name in autoBackupsToPrune(names)) {
        try {
          await File(p.join(path, name)).delete();
        } catch (_) {}
      }
    }
    container.invalidate(lastBackupProvider);
    if (context != null && context.mounted) {
      final l10n = context.l10n;
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      if (closes) Navigator.pop(context);
      botToast(
        l10n.backup_created,
        tone: ShioriToastTone.success,
        second: 5,
        actions: [
          ShioriToastAction(l10n.share, () {
            shareBackupFile(zipPath, title: l10n.share_backup_file, at: origin);
          }),
        ],
      );
    }
  } catch (e, stack) {
    if (scheduled) rethrow;
    toastBackupFailure(e, stack);
  }
}

void toastBackupFailure(Object e, StackTrace stack) => toastError(
  e,
  stack: stack,
  source: 'backup',
  seconds: 7,
  message: localizedMessage(
    (l10n) => l10n.backup_failed(errorToastMessage(e, maxLength: 120)),
  ),
);

/// Keys and sign-ins only go into encrypted files or the local safety copy
Future<String> writeMangayomiBackupZip({
  required String directory,
  int compressionLevel = 6,
  bool scheduled = false,
  bool encrypt = true,
  bool safetyCopy = false,
  bool signIns = false,
  String? password,
  @visibleForTesting
  ZipFileEncoder Function({String? password})? zipEncoderFactory,
}) async {
  String? devicePassword;
  if (password == null &&
      encrypt &&
      (settingsRepository.currentOrNull?.backupEncryptionEnabled ?? false)) {
    devicePassword = await BackupPasswordStorage.get();
    if (devicePassword == null) {
      throw Exception(localizedMessage((l10n) => l10n.backup_password_missing));
    }
  }
  final locked = signIns && !scheduled && (password ?? devicePassword) != null;
  final secrets = locked
      ? await BackupSecrets.onThisDevice(strict: true)
      : null;
  final regExp = RegExp(r'[^a-zA-Z0-9 .()\-\s]');
  final name =
      '${scheduled ? autoBackupPrefix : 'tabiyomi_'}${DateTime.now().toString().replaceAll(regExp, '_').replaceAll(' ', '_')}';
  final _Backup backup = (
    path: p.join(directory, '$name.backup'),
    entry: name,
    level: compressionLevel,
    password: password ?? devicePassword,
    lock: locked ? newBackupLock() : null,
    safetyCopy: safetyCopy,
    apart: {
      'device': deviceKind,
      if (safetyCopy) 'safetyCopy': true,
      'backupEncryptionPassword': ?devicePassword,
      BackupSecrets.section: ?secrets?.toJson(),
    },
    picks: [
      for (final MapEntry(:key, :value) in SeriesPicks.changedSince(0).entries)
        (
          key,
          {'mangaId': key, 'at': value.changedAt, 'choices': value.choices},
        ),
    ],
  );
  await dbWriteQueue.run(() {});
  if (zipEncoderFactory == null) {
    await _writeOffTheUi(backup, isar.directory!);
  } else {
    await _writeBackupZip(backup, zipEncoderFactory);
  }
  return backup.path;
}

typedef _Backup = ({
  String path,
  String entry,
  int level,
  String? password,
  BackupLock? lock,
  bool safetyCopy,

  Map<String, dynamic> apart,
  List<(int, Map<String, dynamic>)> picks,
});

/// Separate method so the isolate closure only captures these
Future<void> _writeOffTheUi(_Backup backup, String database) =>
    Isolate.run(() async {
      isar = await StorageProvider().initDB(database);
      try {
        await _writeBackupZip(backup, null);
      } finally {
        await isar.close();
      }
    });

Map<String, dynamic> _rowsOf(_Backup backup) {
  final safetyCopy = backup.safetyCopy;
  final titles = safetyCopy
      ? mangaRepository.getAll()
      : [
          for (final title in mangaRepository.getFavoritesAnd({
            ...chapterRepository.mangaIdsWithReadChapters(),
            for (final t in trackRepository.getAll()) ?t.mangaId,
            for (final h in historyRepository.getAll()) ?h.mangaId,
          }))
            if (!isOpenedVideo(title)) title,
        ];
  final exportedMangaIds = safetyCopy ? null : {for (final m in titles) ?m.id};
  bool exported(int? mangaId) =>
      exportedMangaIds == null || exportedMangaIds.contains(mangaId);
  final chapters = chapterRepository
      .getAll()
      .where((c) => exported(c.mangaId))
      .toList();
  final chapterIds = {for (final c in chapters) c.id};
  final now = DateTime.now().millisecondsSinceEpoch;
  final rows = <String, dynamic>{
    "version": "2",
    "manga": titles.map((e) {
      final json = e.toJson();
      if (e.coverStamp != null) {
        json
          ..remove('customCoverImage')
          ..remove('coverStamp');
      }
      return json;
    }).toList(),
    "categories": categoryRepository.getAll().map((e) => e.toJson()).toList(),
    "chapters": chapters.map((e) => e.toJson()).toList(),
    "downloads": downloadRepository
        .getAll()
        .where((d) => exportedMangaIds == null || chapterIds.contains(d.id))
        .map((e) => e.toJson())
        .toList(),
    "tracks": trackRepository
        .getAll()
        .where((t) => exported(t.mangaId))
        .map((e) => safetyCopy ? e.toJsonHere() : e.toJson())
        .toList(),
    "history": historyRepository
        .getAll()
        .where((h) => exported(h.mangaId))
        .map((e) => e.toJson())
        .toList(),
    "updates": updateRepository
        .getAll()
        .where((u) => exported(u.mangaId))
        .map((e) => e.toJson())
        .toList(),
    // Session cookies are sign-ins, they go in the secrets
    "settings": settingsRepository
        .getAll()
        .map((e) => e.toJson()..['cookiesList'] = [])
        .toList(),
    "extensions_preferences": sourcePreferenceRepository
        .getAll()
        .map((e) => e.toJson())
        .toList(),
    "extensions_string_preferences": [
      for (final v in sourcePreferenceRepository.getAllStringValues())
        if (!LnReaderPreferences.webStorage.contains(v.key) &&
            (v.expiresAt == null || v.expiresAt! > now))
          v.toJson(),
    ],
    "extensions": sourceRepository.getAll().map((e) => e.toJson()).toList(),
    "customButtons": customButtonRepository
        .getAll()
        .map((e) => e.toJson())
        .toList(),
    "words": vocabularyRepository.getAll().map((e) => e.toJson()).toList(),
    "seriesPicks": [
      for (final (mangaId, picks) in backup.picks)
        if (exported(mangaId)) picks,
    ],
    "readingDays": readingDayRepository
        .getAll()
        .map((e) => e.toJson())
        .toList(),
  };
  if (backup.password == null && !safetyCopy) leaveOutAccounts(rows);
  return rows..addAll(backup.apart);
}

/// The JSON can hold keys and passwords, only write it to disk zipped
Future<void> _writeBackupZip(
  _Backup backup,
  ZipFileEncoder Function({String? password})? zipEncoderFactory,
) async {
  final partPath = '${backup.path}.tmp';
  final zipFile = File(partPath);
  final password = backup.password;
  final zipPassword = password == null
      ? null
      : zipPasswordFor(password, backup.lock);
  final encoder =
      zipEncoderFactory?.call(password: zipPassword) ??
      ZipFileEncoder(password: zipPassword);
  var encoderOpened = false;
  var completed = false;

  try {
    final rows = isar.txnSync(() => _rowsOf(backup));
    final json = utf8.encode(jsonEncode(rows));
    encoder.create(partPath, level: backup.level);
    encoderOpened = true;
    encoder.addArchiveFile(
      ArchiveFile.bytes(backupEntryName(backup.entry, backup.lock), json),
    );
    try {
      await encoder.close();
    } finally {
      encoderOpened = false;
    }
    await zipFile.rename(backup.path);
    completed = true;
  } finally {
    // No logger on this isolate
    if (encoderOpened) {
      try {
        await encoder.close();
      } catch (_) {}
    }
    if (!completed) {
      try {
        if (await zipFile.exists()) await zipFile.delete();
      } catch (_) {}
    }
  }
}

Future<void> shareBackupFile(
  String path, {
  required String title,
  required Rect? at,
}) => shareOrCopy(
  ShareParams(
    files: [XFile(path)],
    subject: p.basename(path),
    title: title,
    sharePositionOrigin: at,
  ),
);
