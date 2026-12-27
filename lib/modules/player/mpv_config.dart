import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:path/path.dart' as p;

Future<bool> lacksMpvConfig(Directory dir) async =>
    !await File(p.join(dir.path, 'mpv.conf')).exists() &&
    !await File(p.join(dir.path, 'input.conf')).exists();

Future<void> unpackMpvConfig(Directory dir) async {
  final bytes = await rootBundle.load("assets/mangayomi_mpv.zip");
  final archive = ZipDecoder().decodeBytes(bytes.buffer.asUint8List());
  final folders = {
    'shaders': const ['.glsl'],
    'scripts': const ['.js', '.lua'],
  };
  for (final folder in folders.keys) {
    await Directory(p.join(dir.path, folder)).create(recursive: true);
  }
  await Future.wait([
    for (final file in archive.files)
      if (const ['mpv.conf', 'input.conf'].contains(file.name) ||
          (folders[p.posix.dirname(file.name)]?.contains(
                p.posix.extension(file.name),
              ) ??
              false))
        File(p.join(dir.path, file.name)).writeAsBytes(file.content),
  ]);
}

Future<void> setupMpvConfig() async {
  try {
    final dir = (await StorageProvider().getMpvDirectory())!;
    if (await lacksMpvConfig(dir)) await unpackMpvConfig(dir);
  } catch (e) {
    // Android needs a permission granted later, so a later launch retries
    if (kDebugMode) debugPrint('mpv config setup skipped: $e');
  }
}
