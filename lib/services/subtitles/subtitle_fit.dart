library;

import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:mangayomi/services/subtitles/subtitle_lines.dart';

typedef _Span = ({double from, double to});

class SubtitleFit {
  const SubtitleFit(this.rate, this.moves);

  final double rate;
  final List<({double from, double by})> moves;

  bool get inTime => rate == 1 && moves.every((move) => move.by.abs() < 0.1);

  double _at(double seconds) {
    final at = seconds * rate;
    return at + moves.lastWhere((move) => move.from <= at).by;
  }

  Duration call(Duration time) => Duration(
    milliseconds: max(0, (_at(time.inMilliseconds / 1000) * 1000).round()),
  );
}

const _step = 0.05, _reach = 300;
const _places = _reach * 2 * 20 + 2;

const _rates = [
  1.0,
  25 / 24,
  24 / 25,
  25 / 23.976,
  23.976 / 25,
  24 / 23.976,
  23.976 / 24,
];

const _jump = 7.0, _over = 0.3;

const _alike = 0.25;

/// Above _most it's moving signs, fitting them takes 100s of MB
const _fewest = 20, _most = 3000;

bool canFit(List<SubtitleLine> lines) =>
    lines.length >= _fewest && lines.length <= _most;

List<_Span> _spans(List<SubtitleLine> lines) {
  final found = <_Span>[];
  for (final line in lines) {
    final from = line.start.inMilliseconds / 1000;
    final to = min(line.end.inMilliseconds / 1000, from + 10);
    if (to - from < 0.2) continue;
    if (found.isNotEmpty &&
        from - found.last.from < 0.1 &&
        (to - found.last.to).abs() < 0.1) {
      continue;
    }
    found.add((from: from, to: to));
  }
  return found;
}

Float64List _lie(Iterable<_Span> a, List<_Span> others) {
  final slopes = Float64List(_places);
  for (final a in a) {
    for (final b in others) {
      final first = b.from - a.to, last = b.to - a.from;
      if (first < -_reach || last > _reach) continue;
      final la = a.to - a.from, lb = b.to - b.from;
      final rise = _step / max(la, lb);
      void corner(double at, double by) {
        final place = (at + _reach) / _step;
        final low = place.floor();
        slopes[low] += by * (low + 1 - place);
        slopes[low + 1] += by * (place - low);
      }

      corner(first, rise);
      corner(first + min(la, lb), -rise);
      corner(first + max(la, lb), -rise);
      corner(last, rise);
    }
  }
  var slope = 0.0, height = 0.0;
  for (var o = 0; o < _places; o++) {
    height += slope;
    slope += slopes[o];
    slopes[o] = height;
  }
  return slopes;
}

int _top(Float64List heights) {
  var top = 0;
  for (var o = 1; o < _places; o++) {
    if (heights[o] > heights[top]) top = o;
  }
  return top;
}

SubtitleFit? fitSubtitle(List<SubtitleLine> found, List<SubtitleLine> own) {
  final ours = _spans(own), theirs = _spans(found);
  if (ours.isEmpty || theirs.isEmpty) return null;
  List<_Span> at(double rate) => [
    for (final span in theirs) (from: span.from * rate, to: span.to * rate),
  ];
  var rate = 1.0, best = 0.0;
  for (final r in _rates) {
    final heights = _lie(at(r), ours);
    final top = heights[_top(heights)] * (r == 1 ? 1.15 : 1);
    if (top > best) (rate, best) = (r, top);
  }
  final fit = SubtitleFit(rate, _movesOf(at(rate), ours));
  return _together(theirs, ours, fit) < _alike ? null : fit;
}

Future<SubtitleFit?> fitSubtitleApart(
  List<SubtitleLine> found,
  List<SubtitleLine> own,
) => Isolate.run(() => fitSubtitle(found, own));

List<({double from, double by})> _movesOf(
  List<_Span> theirs,
  List<_Span> ours,
) {
  final came = [for (final _ in theirs) Int16List(_places)];
  var sum = Float64List(_places);
  double paid(int o) => sum[o] - _over * _step * o;
  for (final (i, line) in theirs.indexed) {
    final next = _lie([line], ours);
    if (i > 0) {
      final gap = ((line.from - theirs[i - 1].from) / _step).floor();
      final beyond = Int16List(_places + 1)..[_places] = -1;
      for (var o = _places - 1; o >= 0; o--) {
        final last = beyond[o + 1];
        beyond[o] = last < 0 || paid(o) > paid(last) ? o : last;
      }
      var before = 0, k = 0;
      for (var o = 0; o < _places; o++) {
        for (; k <= min(o + gap, _places - 1); k++) {
          if (sum[k] > sum[before]) before = k;
        }
        var from = before, most = sum[before];
        if (beyond[k] case final far when far >= 0) {
          final over = paid(far) + _over * _step * (o + gap);
          if (over > most) (from, most) = (far, over);
        }
        most -= _jump;
        if (sum[o] >= most) (from, most) = (-1, sum[o]);
        came[i][o] = from;
        next[o] += most;
      }
    }
    sum = next;
  }
  var place = _top(sum);
  double by() => place * _step - _reach;
  final moves = <({double from, double by})>[];
  for (var i = theirs.length - 1; i > 0; i--) {
    if (came[i][place] < 0) continue;
    moves.add((from: theirs[i].from, by: by()));
    place = came[i][place];
  }
  moves.add((from: double.negativeInfinity, by: by()));
  return moves.reversed.toList();
}

double _together(List<_Span> theirs, List<_Span> ours, SubtitleFit fit) {
  const near = 0.35;
  double met(double off) {
    var i = 0, met = 0;
    for (final span in theirs) {
      final at = fit._at(span.from) + off;
      while (i > 0 && ours[i - 1].from >= at - near) {
        i--;
      }
      while (i < ours.length && ours[i].from < at - near) {
        i++;
      }
      if (i < ours.length && ours[i].from <= at + near) met++;
    }
    return met / theirs.length;
  }

  const elsewhere = [-13.7, -9.1, -5.3, 4.9, 8.3, 12.9];
  final chance = elsewhere.map(met).reduce((a, b) => a + b) / elsewhere.length;
  return (met(0) - chance) / (1 - chance);
}

final _arrow = RegExp(r'^(\s*)(\S+)(\s*-->\s*)(\S+)(.*)$');
final _event = RegExp(r'^((?:Dialogue|Comment):[^,]*,)([^,]+),([^,]+)(,.*)$');

String retimed(String file, Duration Function(Duration) to) {
  String two(int n) => '$n'.padLeft(2, '0');
  String moved(String time, {bool ass = false}) {
    final read = subtitleTimeOf(time);
    if (read == null) return time;
    final t = to(read);
    final rest = '${two(t.inMinutes % 60)}:${two(t.inSeconds % 60)}';
    final ms = t.inMilliseconds % 1000;
    return ass
        ? '${t.inHours}:$rest.${two(ms ~/ 10)}'
        : '${two(t.inHours)}:$rest${time.contains(',') ? ',' : '.'}'
              '${'$ms'.padLeft(3, '0')}';
  }

  return [
    for (final row in file.replaceAll('\r', '').split('\n'))
      if (_arrow.firstMatch(row) case final m?)
        '${m[1]}${moved(m[2]!)}${m[3]}${moved(m[4]!)}${m[5]}'
      else if (_event.firstMatch(row) case final m?)
        '${m[1]}${moved(m[2]!, ass: true)},${moved(m[3]!, ass: true)}${m[4]}'
      else
        row,
  ].join('\n');
}
