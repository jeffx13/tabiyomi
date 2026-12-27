import 'dart:async';

import 'package:flutter/foundation.dart';

final downloadRetryDue = ValueNotifier<bool>(false);

class DownloadRound {
  DownloadRound({
    required this.queueEmpty,
    required this.stillFailed,
    this.pause = const Duration(seconds: 10),
  });

  final Future<bool> Function() queueEmpty;

  final bool Function(int id) stillFailed;

  final Duration pause;

  final _done = <int>{};
  final _failed = <int>{};
  final _retried = <int>{};
  Timer? _waiting;

  bool isRetry(int id) => _retried.contains(id);

  void succeeded(int id) {
    _done.add(id);
    _failed.remove(id);
  }

  void failed(int id) => _failed.add(id);

  Future<void> settle({
    required Future<void> Function(List<int> ids) retry,
    required void Function(int done, List<int> failed) tell,
  }) async {
    if (!await queueEmpty() || _waiting != null) return;
    final still = [..._failed.where(stillFailed)];
    final fresh = [
      for (final id in still)
        if (_retried.add(id)) id,
    ];
    if (fresh.isNotEmpty) {
      downloadRetryDue.value = true;
      _waiting = Timer(pause, () async {
        _waiting = null;
        final ids = [...fresh.where(stillFailed)];
        await (ids.isEmpty ? settle(retry: retry, tell: tell) : retry(ids));
        downloadRetryDue.value = _waiting != null;
      });
      return;
    }
    final done = _done.length;
    _done.clear();
    _failed.clear();
    _retried.clear();
    if (still.isNotEmpty) tell(done, still);
  }
}
