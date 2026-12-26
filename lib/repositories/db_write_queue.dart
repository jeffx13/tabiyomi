import 'dart:async';

import 'package:async/async.dart' show StreamGroup;
import 'package:isar_community/isar.dart';
import 'package:mangayomi/utils/stream_throttle.dart';

class DbWriteQueue {
  Future<void>? _last;

  // One write at a time, or they overlap in Isar's transaction
  Future<T> run<T>(FutureOr<T> Function() body) {
    final result =
        _last?.then((_) => body()) ?? Future<T>.microtask(() => body());
    final done = _last = result.then<void>((_) {}, onError: (_) {});
    done.then((_) {
      if (_last == done) _last = null;
    });
    return result;
  }

  /// Isar watchers miss a write already running when they subscribe
  Stream<void> heard(Stream<void> changes) => switch (_last) {
    null => changes,
    final writing => StreamGroup.merge([changes, Stream.fromFuture(writing)]),
  };
}

final dbWriteQueue = DbWriteQueue();

extension LiveQuery<OBJ, R> on QueryBuilder<OBJ, R, QQueryOperations> {
  Stream<List<R>> live({Duration pace = Duration.zero}) {
    final query = build();
    return rereading(
      dbWriteQueue.heard(query.watchLazy(fireImmediately: true)),
      query.findAll,
      pace: pace,
    );
  }
}
