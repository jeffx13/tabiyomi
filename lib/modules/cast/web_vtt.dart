import 'dart:convert';

import 'package:mangayomi/services/subtitles/subtitle_lines.dart';

String toWebVtt(String text) {
  var plain = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (plain.startsWith('\uFEFF')) plain = plain.substring(1);
  if (plain.startsWith('WEBVTT')) return plain;
  if (plain.contains('[Events]')) return _fromAss(plain);
  final body = [for (final line in plain.split('\n')) _cueTimes(line) ?? line]
      .join('\n')
      .replaceAll(RegExp(r'\{\\[^}]*\}'), '');
  return 'WEBVTT\n\n$body';
}

String? _cueTimes(String line) {
  final [first, ...rest] = line.split('-->');
  if (rest.length != 1) return null;
  final start = subtitleTimeOf(first), end = subtitleTimeOf(rest.single);
  return start == null || end == null
      ? null
      : '${_vttTime(start)} --> ${_vttTime(end)}';
}

String _fromAss(String script) {
  var fields = const ['layer', 'start', 'end', 'style', 'name'];
  var count = 10;
  var events = false;
  final cues = <(Duration, Duration, String)>[];
  for (final line in const LineSplitter().convert(script)) {
    if (line.startsWith('[')) {
      events = line.trim() == '[Events]';
    } else if (events && line.startsWith('Format:')) {
      fields = [
        for (final f in line.substring(7).split(',')) f.trim().toLowerCase(),
      ];
      count = fields.length;
    } else if (events && line.startsWith('Dialogue:')) {
      final parts = line.substring(9).split(',');
      if (parts.length < count) continue;
      final start = subtitleTimeOf(parts[fields.indexOf('start')]);
      final end = subtitleTimeOf(parts[fields.indexOf('end')]);
      final raw = parts.sublist(count - 1).join(',');
      if (start == null || end == null || RegExp(r'\\p[1-9]').hasMatch(raw)) {
        continue;
      }
      final words = raw
          .replaceAll(RegExp(r'\{[^}]*\}'), '')
          .replaceAll(RegExp(r'\\[Nn]'), '\n')
          .replaceAll(r'\h', ' ')
          .replaceAll('&', '&amp;')
          .replaceAll('<', '&lt;')
          // An empty line would end the cue
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .join('\n');
      if (words.isNotEmpty) cues.add((start, end, words));
    }
  }
  cues.sort(
    (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
  );
  return [
    'WEBVTT',
    '',
    for (final (start, end, words) in cues) ...[
      '${_vttTime(start)} --> ${_vttTime(end)}',
      words,
      '',
    ],
  ].join('\n');
}

String _vttTime(Duration time) {
  final ms = time.inMilliseconds;
  String pad(int value, [int width = 2]) =>
      value.toString().padLeft(width, '0');
  return '${pad(ms ~/ 3600000)}:${pad(ms ~/ 60000 % 60)}:'
      '${pad(ms ~/ 1000 % 60)}.${pad(ms % 1000, 3)}';
}
