import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/chunked_rc4.dart';

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

List<int> _bytes(String hex) => [
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
];

void main() {
  test('seals as RC4 does', () {
    for (final (key, text, sealed) in const [
      ('Key', 'Plaintext', 'bbf316e8d940af0ad3'),
      ('Wiki', 'pedia', '1021bf0420'),
      ('Secret', 'Attack at dawn', '45a01f645fc35b383552544b9bf5'),
    ]) {
      expect(_hex(ChunkedRc4(key).apply(utf8.encode(text))), sealed);
    }
  });

  test("a Qidian audiobook's first bytes open to an MP3's tag", () {
    final cipher = ChunkedRc4('0056e71f425ad152b0fad47e359df553');
    final head = cipher.apply(_bytes('96be6e9360ee7ceb2434cb750ab48da3'));
    expect(ascii.decode(head.take(3).toList()), 'ID3');
  });

  test('reads from any place, in pieces of any size', () async {
    final cipher = ChunkedRc4('secret', chunk: 8);
    final plain = [for (var i = 1; i <= 24; i++) i];
    final sealed = cipher.apply(plain);
    for (var at = 0; at < sealed.length; at++) {
      for (final size in [1, 3, 8, 24]) {
        final pieces = [
          for (var i = at; i < sealed.length; i += size)
            sealed.sublist(i, (i + size).clamp(0, sealed.length)),
        ];
        final opened = await cipher
            .open(Stream.fromIterable(pieces), offset: at)
            .expand((bytes) => bytes)
            .toList();
        expect(opened, plain.sublist(at), reason: 'from $at by $size');
      }
    }
  });
}
