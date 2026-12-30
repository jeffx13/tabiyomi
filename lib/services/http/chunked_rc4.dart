import 'dart:convert';
import 'dart:typed_data';

/// RC4 restarts every chunk to allow seeking, as Qidian audiobooks do
class ChunkedRc4 {
  ChunkedRc4(String key, {this.chunk = 51200})
    : assert(key != '' && chunk > 0),
      _stream = _keystream(utf8.encode(key), chunk);

  final int chunk;
  final Uint8List _stream;

  Uint8List apply(List<int> bytes, {int offset = 0}) {
    final out = Uint8List(bytes.length);
    var at = offset % chunk;
    for (var i = 0; i < out.length; i++) {
      out[i] = bytes[i] ^ _stream[at];
      if (++at == chunk) at = 0;
    }
    return out;
  }

  Stream<List<int>> open(Stream<List<int>> file, {int offset = 0}) =>
      file.map((bytes) {
        final opened = apply(bytes, offset: offset);
        offset += bytes.length;
        return opened;
      });

  static Uint8List _keystream(List<int> key, int length) {
    final state = Uint8List.fromList([for (var i = 0; i < 256; i++) i]);
    void swap(int a, int b) {
      final was = state[a];
      state[a] = state[b];
      state[b] = was;
    }

    for (var i = 0, j = 0; i < 256; i++) {
      j = (j + state[i] + key[i % key.length]) & 0xFF;
      swap(i, j);
    }
    final stream = Uint8List(length);
    for (var i = 0, a = 0, b = 0; i < length; i++) {
      a = (a + 1) & 0xFF;
      b = (b + state[a]) & 0xFF;
      swap(a, b);
      stream[i] = state[(state[a] + state[b]) & 0xFF];
    }
    return stream;
  }
}
