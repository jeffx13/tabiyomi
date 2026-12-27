import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mangayomi/modules/manga_reader/subsampling_scale_image_view/src/ffi_image_decoder.dart';
import 'package:mangayomi/modules/manga_reader/subsampling_scale_image_view/src/subsampling_image_resolver.dart';
import 'package:path/path.dart' as p;

import '../../support/test_paths.dart';

const _corners = {
  'top left': (200, 40, 40),
  'top right': (40, 160, 60),
  'bottom left': (50, 70, 210),
  'bottom right': (220, 190, 40),
};

img.Image _upright() {
  final page = img.Image(width: 320, height: 480);
  for (final pixel in page) {
    final row = pixel.y < 240 ? 'top' : 'bottom';
    final (r, g, b) = _corners['$row ${pixel.x < 160 ? 'left' : 'right'}']!;
    pixel.setRgb(r, g, b);
  }
  return page;
}

img.Image _asStored(img.Image page, int turn) => switch (turn) {
  2 => img.flipHorizontal(page),
  3 => img.copyRotate(page, angle: 180),
  4 => img.flipVertical(page),
  5 => img.flipHorizontal(img.copyRotate(page, angle: 90)),
  6 => img.copyRotate(page, angle: 270),
  7 => img.flipHorizontal(img.copyRotate(page, angle: 270)),
  8 => img.copyRotate(page, angle: 90),
  _ => page,
};

Future<String> _readable(String path) async {
  try {
    await ffiImageDecoder.getImageDimensionsAsync(path);
    return path;
  } catch (_) {
    return (await convertWithFlutterToBmp(path))!;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  setUp(() {
    folder = useTestFolders();
    // Teardown must wait for files to close before the folder is deleted
    addTearDown(() async {
      ffiImageDecoder.clearCache();
      await expectLater(
        ffiImageDecoder.getImageDimensionsAsync(p.join(folder.path, 'none')),
        throwsStateError,
      );
      await ffiImageDecoder.stop();
    });
  });

  Future<List<String>> corners(
    String path,
    (int, int, int, int) part, {
    int sample = 1,
  }) async {
    final (left, top, right, bottom) = part;
    final result = await ffiImageDecoder.decodeRegionAsync(
      DecodeParams(
        filePath: path,
        left: left,
        top: top,
        right: right,
        bottom: bottom,
        sampleSize: sample,
      ),
    );
    expect(result.error, isNull);
    final width = (right - left) ~/ sample;
    final height = (bottom - top) ~/ sample;
    final image = await imageFromNativePixels(
      result.pointerAddress!,
      width,
      height,
    );
    final pixels = (await image.toByteData())!;
    image.dispose();
    String at(int x, int y) {
      final i = (y * width + x) * 4;
      final (r, g, b) = (
        pixels.getUint8(i),
        pixels.getUint8(i + 1),
        pixels.getUint8(i + 2),
      );
      int far((int, int, int) c) =>
          (c.$1 - r).abs() + (c.$2 - g).abs() + (c.$3 - b).abs();
      return _corners.entries
          .reduce((a, b) => far(a.value) <= far(b.value) ? a : b)
          .key;
    }

    return [
      at(3, 3),
      at(width - 4, 3),
      at(3, height - 4),
      at(width - 4, height - 4),
    ];
  }

  for (var turn = 1; turn <= 8; turn++) {
    test('a photo turned as EXIF says with $turn stands upright', () async {
      final stored = _asStored(_upright(), turn);
      stored.exif.imageIfd.orientation = turn;
      final file = File(p.join(folder.path, '$turn.jpg'))
        ..writeAsBytesSync(img.encodeJpg(stored, quality: 95));
      final path = await _readable(file.path);
      expect(await ffiImageDecoder.getImageDimensionsAsync(path), [320, 480]);
      expect(await corners(path, (0, 0, 320, 480)), _corners.keys);
      expect(await corners(path, (0, 0, 320, 480), sample: 4), _corners.keys);
      expect(await corners(path, (100, 20, 300, 200)), [
        'top left',
        'top right',
        'top left',
        'top right',
      ]);
      expect(await corners(path, (200, 180, 310, 460)), [
        'top right',
        'top right',
        'bottom right',
        'bottom right',
      ]);
    });
  }
}
