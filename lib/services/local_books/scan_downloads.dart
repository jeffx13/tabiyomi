import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:mangayomi/services/local_books/local_directory_access.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/utils/connectivity.dart';

Future<bool> _onWifi() async {
  try {
    final links = await Connectivity().checkConnectivity();
    return isUnmetered(links);
  } catch (_) {
    return false;
  }
}

class ScanDownloads {
  final _wanted = <String>{};

  final _downloading = <String>{};

  Timer? _rescan;

  void forget() => _wanted.clear();

  bool onDevice(String path) {
    if (!LocalDirectoryAccess.notDownloaded.contains(path)) return true;
    _wanted.add(path);
    return false;
  }

  Future<void> fetch(void Function() rescan) async {
    final queue = _wanted.difference(_downloading).toList()
      ..sort(compareFileNames);
    _wanted.clear();
    if (queue.isEmpty || !await _onWifi()) return;
    _downloading.addAll(queue);
    Future<void> next() async {
      while (queue.isNotEmpty) {
        final path = queue.removeAt(0);
        try {
          if (await LocalDirectoryAccess.ensureDownloaded(path)) {
            _scanSoon(rescan);
          }
        } finally {
          _downloading.remove(path);
        }
      }
    }

    await Future.wait([for (var i = 0; i < 3; i++) next()]);
  }

  void _scanSoon(void Function() rescan) {
    _rescan ??= Timer(const Duration(seconds: 3), () {
      _rescan = null;
      rescan();
    });
  }
}
