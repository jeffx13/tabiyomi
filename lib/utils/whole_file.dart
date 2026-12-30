import 'dart:io';

final _writing = <String, Future<void>>{};

extension WholeFile on File {
  Future<void> writeWhole(List<int> bytes) =>
      _put((part) => part.writeAsBytes(bytes, flush: true));

  Future<void> writeWholeString(String text) =>
      _put((part) => part.writeAsString(text, flush: true));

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
            await part.rename(path);
          } catch (_) {
            if (await part.exists()) await part.delete();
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
