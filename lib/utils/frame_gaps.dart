class FrameGaps {
  final _slice = Stopwatch()..start();

  Future<void> leave() async {
    if (_slice.elapsedMilliseconds < 3) return;
    await Future<void>.delayed(Duration.zero);
    _slice.reset();
  }
}
