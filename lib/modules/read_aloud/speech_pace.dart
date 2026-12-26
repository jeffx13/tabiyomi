import 'package:mangayomi/modules/read_aloud/sentences.dart';

class SpeechPace {
  SpeechPace(this._now);

  final DateTime Function() _now;

  static const _usualPace = 14.0;

  double _heardLength = 0, _heardSeconds = 0;
  ({int offset, DateTime at})? _mark;

  void forget() => _heardLength = _heardSeconds = 0;

  void cut() => _mark = null;

  void heard(String paragraph, int offset, double speed) {
    final mark = _mark;
    final now = _now();
    _mark = (offset: offset, at: now);
    if (mark == null || offset <= mark.offset) return;
    _heardLength += speechLength(paragraph, mark.offset, offset);
    _heardSeconds += now.difference(mark.at).inMicroseconds / 1e6 * speed;
    if (_heardSeconds > 60) {
      _heardLength /= 2;
      _heardSeconds /= 2;
    }
  }

  void heardWhole(
    String paragraph,
    int offset,
    int end,
    DateTime from,
    double speed,
  ) {
    _mark = (offset: offset, at: from);
    heard(paragraph, end, speed);
  }

  double perSecond(double speed) =>
      speed * (_heardSeconds < 2 ? _usualPace : _heardLength / _heardSeconds);
}
