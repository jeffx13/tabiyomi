import 'dart:io';
import 'dart:typed_data';

import 'package:mangayomi/services/sync/storage/sync_storage.dart';
import 'package:mangayomi/services/sync/sync_transport.dart';

class MemoryStorage implements SyncStorage {
  final files = <String, Uint8List>{};

  final asked = <String>[];

  var down = false;

  var full = false;

  StorageRefused? Function(String path)? refuse;

  void Function(String path)? onRead;

  var _clock = DateTime(2026);
  final _written = <String, DateTime>{};

  void _ask(String what) {
    if (down) throw SyncHostUnreachable('down');
    asked.add(what);
  }

  List<String> get names => [
    for (final path in files.keys)
      if (!path.endsWith('.part')) path.split('/').last,
  ]..sort();

  @override
  Future<List<StorageFile>> list(String folder) async {
    _ask('list $folder');
    return [
      for (final MapEntry(key: path, value: bytes) in files.entries)
        if (path.startsWith('$folder/') &&
            !path.substring(folder.length + 1).contains('/'))
          StorageFile(
            path.substring(folder.length + 1),
            size: bytes.length,
            modified: _written[path],
          ),
    ];
  }

  @override
  Future<Uint8List> read(String path) async {
    _ask('read $path');
    onRead?.call(path);
    return files[path] ??
        (throw const StorageRefused(StorageProblem.notFound, 404));
  }

  @override
  Future<void> write(String path, Uint8List bytes) async {
    _ask('write $path');
    if (full) throw const StorageRefused(StorageProblem.full, 507);
    if (refuse?.call(path) case final refused?) throw refused;
    files[path] = bytes;
    _written[path] = _clock = _clock.add(const Duration(seconds: 1));
  }

  @override
  Future<void> move(String from, String to) async {
    _ask('move $from');
    files[to] = files.remove(from)!;
    _written[to] = _written.remove(from)!;
  }

  @override
  Future<void> delete(String path) async {
    _ask('delete $path');
    files.remove(path);
  }

  @override
  Future<List<StorageFile>> listAll(String folder) async {
    _ask('listAll $folder');
    return [
      for (final MapEntry(key: path, value: bytes) in files.entries)
        if (path.startsWith('$folder/'))
          StorageFile(path.substring(folder.length + 1), size: bytes.length),
    ];
  }

  @override
  Future<void> upload(String path, File from) =>
      write(path, from.readAsBytesSync());

  @override
  Future<void> download(
    String path,
    File to, {
    void Function(int got, int? total)? onProgress,
    Future<void>? cancel,
  }) async {
    final bytes = await read(path);
    await saveStream(
      Stream.value(bytes),
      to,
      total: bytes.length,
      onProgress: onProgress,
      cancel: cancel,
    );
  }
}
