import 'dart:io';

import 'package:flutter/services.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:path/path.dart' as p;

const _channel = MethodChannel('com.kodjodevf.mangayomi.lookup');

Future<void> excludeFromBackup(String path) async {
  if (!Platform.isIOS) return;
  try {
    await _channel.invokeMethod<bool>('excludeFromBackup', path);
  } on PlatformException catch (_) {}
}

Future<void> excludeDownloadsFromBackup() async {
  if (!Platform.isIOS) return;
  final documents = await StorageProvider().getDefaultDirectory();
  if (documents == null) return;
  final downloads = Directory(p.join(documents.path, 'downloads'));
  try {
    await downloads.create(recursive: true);
  } on FileSystemException {
    return;
  }
  await excludeFromBackup(downloads.path);
}
