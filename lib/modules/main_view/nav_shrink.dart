class NavShrink {
  static const downTrigger = 90.0;

  static const upRelease = 40.0;

  double _run = 0;
  bool _shrunk = false;

  bool get shrunk => _shrunk;

  bool update(double delta) {
    if (delta == 0) return false;
    if (_run != 0 && (delta < 0) != (_run < 0)) _run = 0;
    _run += delta;

    if (!_shrunk && _run >= downTrigger) {
      _shrunk = true;
      _run = 0;
      return true;
    }
    if (_shrunk && _run <= -upRelease) {
      _shrunk = false;
      _run = 0;
      return true;
    }
    return false;
  }

  bool reset() {
    _run = 0;
    if (!_shrunk) return false;
    _shrunk = false;
    return true;
  }
}
