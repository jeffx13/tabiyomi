import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/save_download.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

Future<File> apkFile(String url) async {
  var status = await Permission.storage.status;
  if (!status.isGranted) {
    await Permission.storage.request();
  }
  Directory? dir = Directory('/storage/emulated/0/Download');
  if (!await dir.exists()) dir = await getExternalStorageDirectory();
  return File('${dir!.path}/${url.split('/').last}');
}

Future<bool> keepsWholeApk(File file, String url) async {
  try {
    final response = await http.head(Uri.parse(url));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
    }
    final length = int.tryParse(response.headers['content-length'] ?? '');
    if (length != null && await file.length() == length) return true;
  } catch (error, stackTrace) {
    recordError(error, stack: stackTrace, source: 'update_dialog');
    return true;
  }
  try {
    await file.delete();
  } catch (error, stackTrace) {
    recordError(error, stack: stackTrace, source: 'update_dialog');
  }
  return false;
}

class ApkDownload {
  final _client = http.Client();

  bool get isCancelled => _cancelled;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _client.close();
  }

  Future<void> save(
    String url,
    File file, {
    required void Function(int received, int total) onProgress,
  }) async {
    try {
      final response = await _client.send(http.Request('GET', Uri.parse(url)));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
      }
      if (_cancelled) return;
      final total = response.contentLength ?? 0;
      onProgress(0, total);
      var shown = 0;
      await saveDownload(
        response.stream,
        file,
        expected: total,
        onReceived: (received) {
          final percent = total > 0 ? received * 100 ~/ total : 0;
          if (percent == shown) return;
          shown = percent;
          onProgress(received, total);
        },
      );
    } finally {
      _client.close();
    }
  }
}
