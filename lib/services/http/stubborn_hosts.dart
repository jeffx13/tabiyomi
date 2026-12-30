library;

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart';

const _part = 8 * 1024 * 1024;

const _patience = Duration(seconds: 30);

/// Some hosts refuse a whole-file request but serve it in ranges
Future<StreamedResponse> sendInParts(Client client, Request request) async {
  final asked = request.headers.entries
      .where((h) => h.key.toLowerCase() == HttpHeaders.rangeHeader)
      .firstOrNull
      ?.value;
  final from = asked == null
      ? 0
      : int.tryParse(RegExp(r'^bytes=(\d+)-$').firstMatch(asked)?[1] ?? '');
  final whole = await client.send(request);
  if (from == null ||
      request.method != 'GET' ||
      whole.statusCode != HttpStatus.forbidden) {
    return whole;
  }
  await whole.stream.listen((_) {}).cancel();

  Future<StreamedResponse> part(int start) => client
      .send(
        Request('GET', request.url)
          ..headers.addAll({
            for (final MapEntry(:key, :value) in request.headers.entries)
              if (key.toLowerCase() != HttpHeaders.rangeHeader) key: value,
            HttpHeaders.rangeHeader: 'bytes=$start-${start + _part - 1}',
          }),
      )
      .timeout(_patience);

  final first = await part(from);
  final total = parseContentRange(first.headers[HttpHeaders.contentRangeHeader])
      ?.total;
  if (first.statusCode != HttpStatus.partialContent || total == null) {
    await first.stream.listen((_) {}).cancel();
    return StreamedResponse(
      const Stream.empty(),
      whole.statusCode,
      headers: whole.headers,
      request: request,
    );
  }

  Stream<List<int>> parts() async* {
    var at = from;
    for (var next = first; ; next = await part(at)) {
      final range = parseContentRange(
        next.headers[HttpHeaders.contentRangeHeader],
      );
      if (next.statusCode != HttpStatus.partialContent || range?.start != at) {
        await next.stream.listen((_) {}).cancel();
        throw ClientException('HTTP ${next.statusCode}', request.url);
      }
      final before = at;
      await for (final bytes in next.stream) {
        at += bytes.length;
        yield bytes;
      }
      if (at >= total) return;
      if (at == before) throw ClientException('Nothing came', request.url);
    }
  }

  return StreamedResponse(
    parts(),
    asked == null ? HttpStatus.ok : HttpStatus.partialContent,
    contentLength: total - from,
    headers: {
      ...first.headers,
      HttpHeaders.contentLengthHeader: '${total - from}',
      HttpHeaders.contentRangeHeader: 'bytes $from-${total - 1}/$total',
    }..removeWhere((name, _) => asked == null && name == 'content-range'),
    request: request,
  );
}

({int start, int total})? parseContentRange(String? header) {
  final match = RegExp(
    r'^bytes\s+(\d+)-\d+/(\d+)$',
    caseSensitive: false,
  ).firstMatch(header?.trim() ?? '');
  if (match == null) return null;
  return (start: int.parse(match.group(1)!), total: int.parse(match.group(2)!));
}

bool isEncrypted(List<int> bytes) =>
    bytes.length >= 1024 &&
    bytes.take(1024).toSet().length > 230 &&
    !const [0xFF, 0x47].contains(bytes.first) &&
    !beginsAsMedia(bytes) &&
    !_isPicture(bytes);

bool beginsAsMedia(List<int> bytes) =>
    const [
      [0x49, 0x44, 0x33], // ID3
      [0x66, 0x4C, 0x61, 0x43], // fLaC
      [0x4F, 0x67, 0x67, 0x53], // OggS
      [0x1A, 0x45, 0xDF, 0xA3], // Matroska, WebM
    ].any((sign) => _begins(bytes, sign)) ||
    bytes.length > 4 &&
        _begins(bytes.sublist(4), const [0x66, 0x74, 0x79, 0x70]) || // ftyp
    // Bare MP3 or AAC frame sync
    bytes.length > 1 && bytes[0] == 0xFF && bytes[1] & 0xE0 == 0xE0;

/// Some hosts put a picture before the video
int videoStart(List<int> bytes) => _isPicture(bytes) ? tsStart(bytes) ?? 0 : 0;

bool _isPicture(List<int> bytes) => const [
  [0x89, 0x50, 0x4E, 0x47],
  [0x47, 0x49, 0x46, 0x38],
  [0xFF, 0xD8, 0xFF],
  [0x42, 0x4D],
  [0x52, 0x49, 0x46, 0x46],
].any((sign) => _begins(bytes, sign));

bool _begins(List<int> bytes, List<int> sign) {
  if (bytes.length < sign.length) return false;
  for (final (i, byte) in sign.indexed) {
    if (bytes[i] != byte) return false;
  }
  return true;
}

int? tsStart(List<int> bytes) {
  for (var i = 0; i + 376 < bytes.length; i++) {
    if (bytes[i] == 0x47 && bytes[i + 188] == 0x47 && bytes[i + 376] == 0x47) {
      return i;
    }
  }
  return null;
}

const _head = 64 * 1024;

Future<(Stream<List<int>>, int)> withoutPicture(Stream<List<int>> part) async {
  final chunks = StreamIterator(part);
  final head = <int>[];
  while (head.length < _head && await chunks.moveNext()) {
    head.addAll(chunks.current);
    if (!_isPicture(head) && head.length > 4) break;
  }
  final start = videoStart(head);
  Stream<List<int>> rest() async* {
    try {
      yield start == 0 ? head : head.sublist(start);
      while (await chunks.moveNext()) {
        yield chunks.current;
      }
    } finally {
      await chunks.cancel();
    }
  }

  return (rest(), start);
}
