import 'package:flutter/foundation.dart';

final downloadRetryDue = ValueNotifier<bool>(false);

final downloadsDone = ValueNotifier<Map<int, int>>(const {});

class DownloadRound {
  DownloadRound({
    required this.queueEmpty,
    required this.stillFailed,
    required this.triesAgain,
  });

  final Future<bool> Function() queueEmpty;

  final bool Function(int id) stillFailed;

  final bool Function() triesAgain;

  final _done = <int>{};
  final _failed = <int>{};

  void succeeded(int id, int? mangaId) {
    _failed.remove(id);
    if (!_done.add(id) || mangaId == null) return;
    final done = downloadsDone.value;
    downloadsDone.value = {...done, mangaId: (done[mangaId] ?? 0) + 1};
  }

  void failed(int id) => _failed.add(id);

  Future<void> settle(void Function(int done, List<int> failed) tell) async {
    if (!await queueEmpty()) return;
    final still = [..._failed.where(stillFailed)];
    if (still.isEmpty && triesAgain()) return;
    final done = _done.length;
    _done.clear();
    _failed.clear();
    downloadsDone.value = const {};
    if (still.isNotEmpty) tell(done, still);
  }
}
