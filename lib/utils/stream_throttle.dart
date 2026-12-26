import 'dart:async';

Stream<T> throttleLatest<T>(Stream<T> source, Duration window) {
  late final StreamController<T> out;
  StreamSubscription<T>? sub;
  Timer? timer;
  late T pending;
  var hasPending = false;

  void flush() {
    timer = null;
    if (!hasPending) return;
    hasPending = false;
    out.add(pending);
    timer = Timer(window, flush);
  }

  out = StreamController<T>(
    onListen: () {
      sub = source.listen(
        (event) {
          if (timer == null) {
            out.add(event);
            timer = Timer(window, flush);
          } else {
            pending = event;
            hasPending = true;
          }
        },
        onError: out.addError,
        onDone: () {
          timer?.cancel();
          if (hasPending) out.add(pending);
          out.close();
        },
      );
    },
    onPause: () => sub?.pause(),
    onResume: () => sub?.resume(),
    onCancel: () {
      timer?.cancel();
      return sub?.cancel();
    },
  );
  return out.stream;
}

Stream<T> rereading<T>(
  Stream<void> changes,
  FutureOr<T> Function() read, {
  Duration pace = Duration.zero,
}) {
  late final StreamController<T> out;
  StreamSubscription<void>? sub;
  Timer? rest;
  var changed = false, reading = false, over = false;

  Future<void> look() async {
    if (!changed || reading || rest != null || out.isPaused) return;
    changed = false;
    reading = true;
    try {
      final found = await read();
      if (out.hasListener) out.add(found);
    } catch (e, stack) {
      if (out.hasListener) out.addError(e, stack);
    }
    reading = false;
    if (!out.hasListener) return;
    if (pace > Duration.zero) {
      rest = Timer(pace, () {
        rest = null;
        look();
      });
    }
    if (over && !changed) {
      await out.close();
    } else {
      await look();
    }
  }

  out = StreamController<T>(
    onListen: () {
      sub = changes.listen(
        (_) {
          changed = true;
          look();
        },
        onError: out.addError,
        onDone: () {
          over = true;
          if (!changed && !reading) out.close();
        },
      );
    },
    onResume: look,
    onCancel: () {
      rest?.cancel();
      return sub?.cancel();
    },
  );
  return out.stream;
}
