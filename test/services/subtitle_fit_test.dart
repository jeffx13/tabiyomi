import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/subtitles/subtitle_fit.dart';
import 'package:mangayomi/services/subtitles/subtitle_lines.dart';

List<SubtitleLine> _talk(int seed, {int lines = 300}) {
  final random = Random(seed);
  var at = 5000;
  return [
    for (var i = 0; i < lines; i++)
      () {
        final start = at += 300 + random.nextInt(6000);
        final end = at += 900 + random.nextInt(2500);
        return _line(start, end);
      }(),
  ];
}

SubtitleLine _line(num start, num end) => (
  start: Duration(milliseconds: start.round()),
  end: Duration(milliseconds: end.round()),
  text: '…',
  second: null,
);

List<SubtitleLine> _as(List<SubtitleLine> lines, num Function(int ms) at) => [
  for (final line in lines)
    _line(at(line.start.inMilliseconds), at(line.end.inMilliseconds)),
];

void main() {
  final own = _talk(1);

  int off(List<SubtitleLine> found) {
    final fit = fitSubtitle(found, own)!;
    return [
      for (final (i, line) in found.indexed)
        (fit(line.start) - own[i].start).inMilliseconds.abs(),
    ].reduce(max);
  }

  test('a file that comes later or sooner is moved', () {
    expect(off(_as(own, (ms) => ms + 15400)), lessThanOrEqualTo(50));
    expect(off(_as(own, (ms) => max(0, ms - 900))), lessThanOrEqualTo(50));
    expect(fitSubtitle(own, own)!.inTime, isTrue);
  });

  test('a file for 25 frames a second is slowed down', () {
    final fast = _as(own, (ms) => (ms - 6200) / (25 / 23.976));
    expect(fitSubtitle(fast, own)!.rate, closeTo(25 / 23.976, 0.0001));
    expect(off(fast), lessThanOrEqualTo(120));
  });

  test('a file with breaks the video lacks is moved piece by piece', () {
    final half = own[150].start.inMilliseconds;
    final broken = _as(own, (ms) => ms < half ? ms : ms + 30000);
    expect(fitSubtitle(broken, own)!.moves, hasLength(2));
    expect(off(broken), lessThanOrEqualTo(50));
  });

  test("a song the video's own leave out moves nothing", () {
    final song = [for (var i = 0; i < 25; i++) _line(i * 200, i * 200 + 190)];
    final sung = [...song, ..._as(own, (ms) => ms + 90000)];
    final fit = fitSubtitle(sung, own)!;
    expect(fit.moves.last.by, closeTo(-90, 0.1));
  });

  test('another episode has no place', () {
    for (var seed = 2; seed < 6; seed++) {
      expect(fitSubtitle(_talk(seed), own), isNull);
    }
  });

  test('the times of SRT, VTT and ASS are written anew', () {
    Duration later(Duration t) => t + const Duration(milliseconds: 61500);
    expect(
      retimed('1\r\n00:00:01,000 --> 00:00:02,500\r\n14:30 it is\r\n', later),
      '1\n00:01:02,500 --> 00:01:04,000\n14:30 it is\n',
    );
    expect(
      retimed('00:01.000 --> 00:02.500 line:90%', later),
      '00:01:02.500 --> 00:01:04.000 line:90%',
    );
    expect(
      retimed(
        r'Dialogue: 0,0:00:01.00,0:00:02.50,Top,,0,0,0,,{\an8}Yes, 1',
        later,
      ),
      r'Dialogue: 0,0:01:02.50,0:01:04.00,Top,,0,0,0,,{\an8}Yes, 1',
    );
  });
}
