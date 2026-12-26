import 'dart:async';

/// Too many source fetches at once stall the isolates
class FetchGate {
  FetchGate(this._maxConcurrent, {this.patience = const Duration(seconds: 10)});
  final int _maxConcurrent;
  final Duration patience;
  int _active = 0;
  final _waiting = <Completer<void>>[];

  Future<void Function()> acquire() async {
    if (_active < _maxConcurrent) {
      _active++;
    } else {
      final completer = Completer<void>();
      _waiting.add(completer);
      await completer.future;
    }
    late final Timer timer;
    void release() {
      if (!timer.isActive) return;
      timer.cancel();
      _release();
    }

    timer = Timer(patience, _release);
    return release;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeAt(0).complete();
    } else {
      _active--;
    }
  }
}
