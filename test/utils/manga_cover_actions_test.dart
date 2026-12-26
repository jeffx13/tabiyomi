import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/manga_cover_actions.dart';

Uint8List bmp(int width, int height) {
  final row = (width * 3 + 3) & ~3;
  final size = 54 + row * height;
  final b = ByteData(size)
    ..setUint8(0, 0x42)
    ..setUint8(1, 0x4D)
    ..setUint32(2, size, Endian.little)
    ..setUint32(10, 54, Endian.little)
    ..setUint32(14, 40, Endian.little)
    ..setInt32(18, width, Endian.little)
    ..setInt32(22, height, Endian.little)
    ..setUint16(26, 1, Endian.little)
    ..setUint16(28, 24, Endian.little)
    ..setUint32(34, row * height, Endian.little);
  return b.buffer.asUint8List()..fillRange(54, size, 0x80);
}

void main() {
  test('a small cover is taken as it is, a big one that is no picture is '
      'not', () async {
    final small = Uint8List(1024);
    expect(await small.fitCover(), same(small));
    expect(await Uint8List(5 * 1024 * 1024).fitCover(), isNull);
  });

  testWidgets('a cover of 5 MB or more is scaled to fit, its shape kept', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final big = bmp(900, 2000);
      expect(big.lengthInBytes, greaterThan(5000000));
      final cover = await big.fitCover();
      expect(cover, isNotNull);
      final frame = await (await ui.instantiateImageCodec(cover!))
          .getNextFrame();
      expect([frame.image.width, frame.image.height], [675, 1500]);
    });
  });
}
