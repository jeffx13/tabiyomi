import 'package:mangayomi/services/local_books/local_identity.dart';
import 'package:mangayomi/services/local_books/scan_report.dart';

class UnreadableBooks {
  final _stamps = <String, String>{};

  final _errors = <String, String>{};

  void forget() {
    _stamps.clear();
    _errors.clear();
  }

  Future<bool> known(String path) async => _stamps[path] == await stampOf(path);

  void failed(String path, String stamp, [Object? error]) {
    _stamps[path] = stamp;
    if (error != null) _errors[path] = '$error';
  }

  void readable(String path) {
    _stamps.remove(path);
    _errors.remove(path);
  }

  UnreadableFile report(String path, String virtualPath, String title) =>
      UnreadableFile(
        path: virtualPath,
        title: title,
        reason: UnreadableReason.cantRead,
        error: _errors[path],
      );
}
