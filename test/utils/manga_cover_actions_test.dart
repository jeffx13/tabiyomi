import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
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
    for (final size in [1024, 1024 * 1024]) {
      final cover = Uint8List(size);
      expect(await cover.fitCover(), same(cover));
    }
    expect(await Uint8List(5 * 1024 * 1024).fitCover(), isNull);
  });

  testWidgets('a moving cover keeps moving', (tester) async {
    await tester.runAsync(() async {
      final frames = img.Image(width: 20, height: 30);
      for (final shade in [60, 200]) {
        frames.addFrame(
          img.Image(width: 20, height: 30)
            ..clear(img.ColorRgb8(shade, shade, shade)),
        );
      }
      final gif = img.encodeGif(frames);
      final cover = Uint8List(400000)..setAll(0, gif);
      expect(await cover.fitCover(), same(cover));
    });
  });

  testWidgets('a cover above 0.3 MB is made smaller, its shape kept', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final (width, height, wide, high) in [
        (1200, 1800, 1000, 1500),
        (400, 600, 400, 600),
        (500, 6000, 500, 6000),
        (1000, 12000, 817, 9798),
      ]) {
        final cover = (await bmp(width, height).fitCover())!;
        expect(cover.lengthInBytes, lessThan(250000));
        final image = (await (await ui.instantiateImageCodec(
          cover,
        )).getNextFrame()).image;
        expect([image.width, image.height], [wide, high]);
        final middle = (await image.toByteData())!.getUint32(
          (high ~/ 2 * wide + wide ~/ 2) * 4,
        );
        expect(middle, 0x808080FF);
      }
    });
  });
}
