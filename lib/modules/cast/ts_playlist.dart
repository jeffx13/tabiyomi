import 'dart:isolate';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:mangayomi/services/local_books/readable_file.dart';

typedef TsCut = ({int offset, int pts});

const _packet = 188;
const _second = 90000;

int? scanTs(Uint8List bytes, int offset, List<TsCut> cuts, [int? table]) {
  for (var at = 0; at + _packet <= bytes.length; at += _packet) {
    if (bytes[at] != 0x47) continue;
    if (bytes[at + 1] & 0x40 == 0) continue;
    final pid = (bytes[at + 1] & 0x1F) << 8 | bytes[at + 2];
    if (pid == 0) {
      table = offset + at;
      continue;
    }
    final adapted = bytes[at + 3] & 0x20 != 0;
    final payload = at + 4 + (adapted ? 1 + bytes[at + 4] : 0);
    if (payload + 14 > at + _packet ||
        bytes[payload] != 0 ||
        bytes[payload + 1] != 0 ||
        bytes[payload + 2] != 1 ||
        bytes[payload + 3] & 0xF0 != 0xE0) {
      continue;
    }
    final key = adapted && bytes[at + 4] > 0 && bytes[at + 5] & 0x40 != 0;
    if (key && bytes[payload + 7] & 0x80 != 0) {
      final p = payload + 9;
      final pts =
          (bytes[p] & 0x0E) << 29 |
          bytes[p + 1] << 22 |
          (bytes[p + 2] & 0xFE) << 14 |
          bytes[p + 3] << 7 |
          bytes[p + 4] >> 1;
      cuts.add((offset: table ?? offset + at, pts: pts));
    }
    table = null;
  }
  return table;
}

String? tsPlaylist(List<TsCut> cuts, int length, Duration total, String url) {
  if (cuts.length < 2) return null;
  final parts = <({int offset, double seconds, bool jump})>[];
  var start = cuts.first;
  var last = cuts.first;
  var offset = 0;
  var jump = false;
  var counted = 0.0;
  for (final cut in cuts.skip(1)) {
    final broken = cut.pts < last.pts || cut.pts - last.pts > 30 * _second;
    if (broken || cut.pts - start.pts >= 6 * _second) {
      final seconds = broken
          ? max(1, (last.pts - start.pts) / _second + 2).toDouble()
          : (cut.pts - start.pts) / _second;
      parts.add((offset: offset, seconds: seconds, jump: jump));
      counted += seconds;
      offset = cut.offset;
      start = cut;
      jump = broken;
    }
    last = cut;
  }
  final rest = total.inMilliseconds / 1000 - counted;
  parts.add((
    offset: offset,
    seconds: rest > 0 ? rest : max(1, (last.pts - start.pts) / _second + 2),
    jump: jump,
  ));
  final longest = parts.map((p) => p.seconds).reduce(max).ceil();
  int size(int i) =>
      (i + 1 < parts.length ? parts[i + 1].offset : length) - parts[i].offset;
  return [
    '#EXTM3U',
    '#EXT-X-VERSION:4',
    '#EXT-X-TARGETDURATION:$longest',
    '#EXT-X-MEDIA-SEQUENCE:0',
    '#EXT-X-PLAYLIST-TYPE:VOD',
    for (final (i, part) in parts.indexed) ...[
      if (part.jump) '#EXT-X-DISCONTINUITY',
      '#EXTINF:${part.seconds.toStringAsFixed(3)},',
      '#EXT-X-BYTERANGE:${size(i)}@${part.offset}',
      url,
    ],
    '#EXT-X-ENDLIST',
    '',
  ].join('\n');
}

Future<String?> tsFilePlaylist(
  ReadableFile file,
  Duration total,
  String url,
) async {
  // Lent Android files need platform channels inside the isolate
  final app = file.lent ? RootIsolateToken.instance : null;
  final (cuts, length) = await Isolate.run(() async {
    if (app != null) BackgroundIsolateBinaryMessenger.ensureInitialized(app);
    final cuts = <TsCut>[];
    var offset = 0;
    int? table;
    while (true) {
      final bytes = await file.read(offset, _packet * 5000);
      if (bytes.length < _packet) break;
      table = scanTs(bytes, offset, cuts, table);
      offset += bytes.length;
    }
    return (cuts, await file.length());
  });
  return length == null ? null : tsPlaylist(cuts, length, total, url);
}
