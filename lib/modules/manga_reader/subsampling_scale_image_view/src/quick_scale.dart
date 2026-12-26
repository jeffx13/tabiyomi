class QuickScale {
  double _lastY = 0;
  double _lastReach = -1;
  bool _zooming = false;

  bool get zooming => _zooming;

  void start(double y) {
    _lastY = y;
    _lastReach = -1;
    _zooming = false;
  }

  double? step(double y, {required double from}) {
    final reach = (y - from).abs() * 2 + 20;
    if (_lastReach < 0) _lastReach = reach;
    final up = y < _lastY;
    final change = (1 - reach / _lastReach).abs() * 0.5;
    _lastY = y;
    _lastReach = reach;
    if (change <= 0.03 && !_zooming) return null;
    _zooming = true;
    return up ? 1 + change : 1 - change;
  }
}
