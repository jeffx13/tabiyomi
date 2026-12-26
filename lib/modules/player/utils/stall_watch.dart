class StallWatch {
  static const patience = 20, between = 60;

  Duration? _position;
  int _still = 0;
  int _sinceOffer = between;

  bool get stalled => _still >= patience;

  bool get due => stalled && _sinceOffer >= between;

  void tick({required bool counts, required Duration position}) {
    _sinceOffer++;
    _still = counts && position == _position ? _still + 1 : 0;
    _position = position;
  }

  void offered() => _sinceOffer = 0;

  void reset() {
    _position = null;
    _still = 0;
    _sinceOffer = between;
  }
}
