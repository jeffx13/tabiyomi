import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_lock.dart';
import 'package:mangayomi/modules/more/widgets/dialog_actions.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/backup_encryption_password_dialog.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/backup_password_storage.dart';

/// Fixed message, a parser error would quote decrypted data
class DamagedBackupException implements Exception {
  const DamagedBackupException(this.message);
  final String message;

  @override
  String toString() => message;
}

Future<Map<String, dynamic>> decodeMangayomiBackup(
  String path,
  BuildContext context, {
  String? password,
}) async {
  var passwordToTry = password;
  var triedStoredPassword = false;
  var wasIncorrect = false;
  final l10n = l10nLocalizations(context)!;

  Never fail(Object error, StackTrace stack) => error is FileSystemException
      ? Error.throwWithStackTrace(error, stack)
      : throw DamagedBackupException(l10n.backup_damaged);

  final ({BackupLock? lock, bool aes}) entry;
  try {
    entry = await _entryOffTheUi(path);
  } catch (error, stack) {
    fail(error, stack);
  }

  while (true) {
    final hideBusy =
        entry.lock != null && passwordToTry != null && context.mounted
        ? showBusyDialog(context, l10n.backup_opening)
        : null;
    try {
      // Don't store the password until the restore succeeds
      return await _readOffTheUi(path, passwordToTry, entry.lock);
    } catch (error, stack) {
      if (!isBackupPasswordError(
        error,
        triedPassword: passwordToTry != null,
        aes: entry.aes,
      )) {
        fail(error, stack);
      }
    } finally {
      hideBusy?.call();
    }
    if (!triedStoredPassword) {
      triedStoredPassword = true;
      final stored = await BackupPasswordStorage.get();
      if (stored != null) {
        passwordToTry = stored;
        continue;
      }
    }
    if (!context.mounted) throw Exception(l10n.password_required_to_restore);
    final entered = await showBackupDecryptPasswordDialog(
      context,
      wasIncorrect: wasIncorrect,
      holdsSecrets: entry.lock != null,
    );
    if (entered == null) throw const RestoreCancelled();
    passwordToTry = entered;
    wasIncorrect = true;
  }
}

class RestoreCancelled implements Exception {
  const RestoreCancelled();
}

Future<({BackupLock? lock, bool aes})> _entryOffTheUi(String path) =>
    Isolate.run(() {
      final stream = InputFileStream(path);
      try {
        final decoder = ZipDecoder()..decodeStream(stream);
        final header = decoder.directory.fileHeaders.first;
        return (
          lock: backupLockOf(header.filename),
          // 99 is WinZip AES
          aes: header.compressionMethod == 99,
        );
      } finally {
        stream.closeSync();
      }
    });

Future<Map<String, dynamic>> _readOffTheUi(
  String path,
  String? password,
  BackupLock? lock,
) => Isolate.run(() {
  final zipPassword = password == null ? null : zipPasswordFor(password, lock);
  final stream = InputFileStream(path);
  try {
    final decoder = ZipDecoder();
    final archive = decoder.decodeStream(stream, password: zipPassword);
    final jsonFile = archive.files.where((f) => f.isFile).firstOrNull;
    if (jsonFile == null) {
      throw const FormatException('Empty backup archive');
    }
    final bytes = jsonFile.content as List<int>;
    if (!backupEntryIsWhole(
      decoder.directory.fileHeaders.first,
      jsonFile,
      bytes,
      zipPassword: zipPassword,
      authenticate: lock != null,
    )) {
      throw const FormatException('The backup is not as it was written');
    }
    return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  } finally {
    stream.closeSync();
  }
});

bool isBackupPasswordError(
  Object error, {
  required bool triedPassword,
  bool aes = false,
}) {
  if (error is FileSystemException) return false;
  if (error is ArchiveException && error.message.contains('password')) {
    return true;
  }
  // ZipCrypto accepts 1 in 256 wrong passwords, then looks damaged
  return triedPassword && !aes;
}

bool isCutShort(String path) {
  final file = File(path).openSync();
  try {
    final start = file.readSync(4);
    if (start.length < 4 ||
        start[0] != 0x50 ||
        start[1] != 0x4b ||
        start[2] != 3 ||
        start[3] != 4) {
      return false;
    }
  } finally {
    file.closeSync();
  }
  final stream = InputFileStream(path);
  try {
    return ZipDecoder().decodeStream(stream).files.isEmpty;
  } on ArchiveException {
    return true;
  } finally {
    stream.closeSync();
  }
}
