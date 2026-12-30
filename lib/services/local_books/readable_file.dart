import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mangayomi/services/local_books/opened_files.dart';

class ReadableFile {
  ReadableFile(String address)
    : _path = address.startsWith('file:')
          ? Uri.parse(address).toFilePath()
          : address;

  final String _path;

  bool get lent => isLentFilm(_path);

  Future<int?> length() async {
    if (lent) return (await OpenedFiles.readLent(_path, 0, 0))?.size;
    final file = File(_path);
    return await file.exists() ? file.length() : null;
  }

  Future<Uint8List> read(int start, int most) async {
    if (lent) {
      final part = await OpenedFiles.readLent(_path, start, most);
      return part?.bytes ?? (throw FileSystemException('Not lent', _path));
    }
    final file = await File(_path).open();
    try {
      await file.setPosition(start);
      return await file.read(most);
    } finally {
      await file.close();
    }
  }

  static const _part = 1 << 20;

  Stream<List<int>> openRead(int start, int end) async* {
    if (!lent) {
      yield* File(_path).openRead(start, end);
      return;
    }
    for (var at = start; at < end;) {
      final bytes = await read(at, min(_part, end - at));
      if (bytes.isEmpty) throw FileSystemException('Cut short', _path);
      yield bytes;
      at += bytes.length;
    }
  }
}
