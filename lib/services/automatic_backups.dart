import 'dart:io';

import 'package:mangayomi/providers/storage_provider.dart';
import 'package:path/path.dart' as p;

const autoBackupPrefix = 'tabiyomi_auto_';

const _autoBackupPrefixes = [autoBackupPrefix, 'mangayomi_auto_'];

String? autoBackupStamp(String name) {
  for (final prefix in _autoBackupPrefixes) {
    if (name.startsWith(prefix)) return name.substring(prefix.length);
  }
  return null;
}

String? newestAutoBackup(Iterable<String> fileNames) =>
    [
      for (final name in fileNames)
        if (autoBackupStamp(name) != null && name.endsWith('.backup')) name,
    ].fold<String?>(
      null,
      (newest, name) =>
          newest == null ||
              autoBackupStamp(name)!.compareTo(autoBackupStamp(newest)!) > 0
          ? name
          : newest,
    );

Future<Directory> automaticBackupDirectory(String chosen) async {
  final storage = StorageProvider();
  if (Platform.isIOS) return (await storage.getIosBackupDirectory())!;
  if (chosen.isNotEmpty) return Directory(chosen);
  return Directory(
    p.join((await storage.getDefaultDirectory())!.path, "backup"),
  );
}
