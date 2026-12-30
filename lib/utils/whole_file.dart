import 'dart:io';

import 'package:mangayomi/utils/platform_utils.dart';

final _writing = <String, Future<void>>{};

/// Windows virus scanners can hold a just written file for a moment
Future<void> _onceFree(Future<void> Function() act) async {
  for (var wait = 20; ; wait *= 2) {
    try {
      return await act();
    } on FileSystemException catch (error) {
      final held = const {5, 32}.contains(error.osError?.errorCode);
      if (!isWindows || !held || wait > 1000) rethrow;
      await Future<void>.delayed(Duration(milliseconds: wait));
    }
  }
}

extension WholeFile on File {
  Future<void> writeWhole(List<int> bytes) =>
      _put((part) => part.writeAsBytes(bytes, flush: true));

  Future<void> writeWholeString(String text) =>
      _put((part) => part.writeAsString(text, flush: true));

  Future<void> copyWhole(File from) => _put((part) => from.copy(part.path));

  Future<void> remove() => _onceFree(() async {
    if (await exists()) await delete();
  });

  Future<void> _put(Future<void> Function(File part) write) {
    final before = _writing[path];
    late final Future<void> own;
    own =
        () async {
          await before?.catchError((_) {});
          await parent.create(recursive: true);
          final part = File('$path.part');
          try {
            await write(part);
            await _onceFree(() => part.rename(path));
          } catch (_) {
            await part.remove();
            rethrow;
          }
        }().whenComplete(() {
          if (identical(_writing[path], own)) _writing.remove(path);
        });
    return _writing[path] = own;
  }

  void writeWholeStringSync(String text) {
    parent.createSync(recursive: true);
    final part = File('$path.part');
    try {
      part
        ..writeAsStringSync(text, flush: true)
        ..renameSync(path);
    } catch (_) {
      if (part.existsSync()) part.deleteSync();
      rethrow;
    }
  }
}
