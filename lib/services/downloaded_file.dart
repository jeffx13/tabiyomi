import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/services/backup_exclusion.dart';
import 'package:path_provider/path_provider.dart';

class DownloadedFile {
  DownloadedFile(this.path, String source, this.downloadBytes)
    : source = Uri.parse(source);

  final String path;

  final Uri source;

  final int downloadBytes;

  static const _idle = Duration(seconds: 30);

  final progress = ValueNotifier<double?>(null);

  final changed = ValueNotifier<int>(0);

  Future<File>? _file;

  Future<File> get file => _file ??= getApplicationSupportDirectory().then(
    (d) => File('${d.path}/$path'),
  );

  Future<int?> size() async {
    final f = await file;
    return f.existsSync() ? f.lengthSync() : null;
  }

  @protected
  bool isWhole(File download) => download.lengthSync() == downloadBytes;

  @protected
  Future<void> release() async {}

  Future<void> download() async {
    if (progress.value != null) return;
    progress.value = 0;
    final f = await file;
    final part = File('${f.path}.part');
    final client = http.Client();
    try {
      final response = await client
          .send(http.Request('GET', source))
          .timeout(_idle);
      if (response.statusCode != 200) {
        throw HttpException('${source.host}: ${response.statusCode}');
      }
      final total = response.contentLength ?? downloadBytes;
      var received = 0;
      part.parent.createSync(recursive: true);
      final bytes = response.stream.timeout(_idle).map((chunk) {
        received += chunk.length;
        progress.value = min(1, received / total);
        return chunk;
      });
      final sink = part.openWrite();
      try {
        await sink.addStream(
          source.path.endsWith('.gz') ? bytes.transform(gzip.decoder) : bytes,
        );
      } finally {
        // Close even after an error, or the part file can't be deleted
        await sink.close().then((_) {}, onError: (Object _) {});
      }
      if (!isWhole(part)) throw FormatException('not whole: $path');
      await release();
      part.renameSync(f.path);
      await excludeFromBackup(f.path);
      changed.value++;
    } finally {
      client.close();
      progress.value = null;
      try {
        if (part.existsSync()) part.deleteSync();
      } on FileSystemException catch (_) {}
    }
  }

  Future<void> delete() async {
    await release();
    final f = await file;
    if (f.existsSync()) f.deleteSync();
    changed.value++;
  }
}
