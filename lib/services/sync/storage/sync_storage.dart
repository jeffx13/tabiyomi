import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:mangayomi/services/sync/sync_transport.dart';

abstract interface class SyncStorage {
  Future<List<StorageFile>> list(String folder);

  Future<Uint8List> read(String path);

  Future<void> write(String path, Uint8List bytes);

  Future<void> move(String from, String to);

  Future<void> delete(String path);

  Future<List<StorageFile>> listAll(String folder);

  Future<void> upload(String path, File from);

  Future<void> download(
    String path,
    File to, {
    void Function(int got, int? total)? onProgress,
    Future<void>? cancel,
  });
}

class StorageCancelled implements Exception {
  const StorageCancelled();
}

Future<void> saveStream(
  Stream<List<int>> stream,
  File to, {
  int? total,
  void Function(int got, int? total)? onProgress,
  Future<void>? cancel,
  Duration idle = const Duration(seconds: 60),
}) async {
  final done = Completer<void>();
  final file = to.openSync(mode: FileMode.write);
  var got = 0;
  late final StreamSubscription<List<int>> data;
  void end([Object? error]) {
    if (done.isCompleted) return;
    error == null ? done.complete() : done.completeError(error);
  }

  data = stream
      .timeout(idle)
      .listen(
        (bytes) {
          try {
            file.writeFromSync(bytes);
          } catch (error) {
            return end(error);
          }
          got += bytes.length;
          onProgress?.call(got, total);
        },
        onError: (Object error) => end(SyncHostUnreachable(error)),
        onDone: () => end(
          total != null && got < total
              ? SyncHostUnreachable('cut off at $got of $total')
              : null,
        ),
        cancelOnError: true,
      );
  unawaited(cancel?.then((_) => end(const StorageCancelled())));
  try {
    await done.future;
  } finally {
    unawaited(data.cancel());
    file.closeSync();
  }
}

class StorageFile {
  const StorageFile(this.name, {this.size = 0, this.modified});

  final String name;
  final int size;
  final DateTime? modified;
}

enum StorageProblem {
  certificate,
  signIn,
  forbidden,
  notFound,

  notStorage,
  conflict,
  locked,
  full,

  expired,

  notSignedIn,

  busy,
  other,
}

class StorageRefused implements Exception {
  const StorageRefused(this.problem, [this.status]);

  final StorageProblem problem;

  final int? status;

  @override
  String toString() =>
      'StorageRefused: ${problem.name}${status == null ? '' : ' ($status)'}';
}
