import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'package:mangayomi/modules/manga_reader/subsampling_scale_image_view/src/ffi_image_decoder.dart';

class Tile {
  final ui.Rect sRect;
  final int sampleSize;
  bool visible = false;
  bool loading = false;
  bool failed = false;
  ui.Image? image;

  int generation = 0;

  Tile({required this.sRect, required this.sampleSize});

  void cancelLoad() {
    generation++;
    if (loading) {
      ffiImageDecoder.cancel(this);
      loading = false;
    }
  }

  void dispose() {
    image?.dispose();
    image = null;
    failed = false;
    cancelLoad();
  }
}

Future<String?> decodeTile(
  Tile tile, {
  required String file,
  required ui.Rect? region,
  required bool cropBorders,
}) async {
  tile.loading = true;
  final generation = tile.generation;
  final rect = region == null
      ? tile.sRect
      : tile.sRect.translate(region.left, region.top);
  final result = await ffiImageDecoder.decodeRegionAsync(
    DecodeParams(
      filePath: file,
      left: rect.left.toInt(),
      top: rect.top.toInt(),
      right: rect.right.toInt(),
      bottom: rect.bottom.toInt(),
      sampleSize: tile.sampleSize,
      cropBorders: cropBorders,
    ),
    cancelToken: tile,
  );
  final pixels = result.pointerAddress;
  if (tile.generation != generation) {
    if (pixels != null) freeNativePixels(pixels);
    return null;
  }
  if (pixels == null) {
    tile.loading = false;
    final error = result.error ?? 'Unknown error';
    return error == 'Cancelled' ? null : error;
  }
  final ui.Image image;
  try {
    image = await imageFromNativePixels(
      pixels,
      (rect.right.toInt() - rect.left.toInt()) ~/ tile.sampleSize,
      (rect.bottom.toInt() - rect.top.toInt()) ~/ tile.sampleSize,
    );
  } catch (e) {
    if (tile.generation != generation) return null;
    tile.loading = false;
    return e.toString();
  }
  if (tile.generation != generation) {
    image.dispose();
    return null;
  }
  tile.image = image;
  tile.loading = false;
  return null;
}

int sampleSizeForScale(double scale, int smallestSide) {
  var sample = 1;
  while (sample * 2 * scale <= 1 && sample * 2 <= smallestSide) {
    sample *= 2;
  }
  return sample;
}

// Multiple of the sample so tiles meet on decoded pixels, no slivers
@visibleForTesting
int tileSide(int length, int sample, int maxTile) {
  final decoded = length / sample;
  final count = max(1, (decoded / maxTile).round());
  return (decoded / count).ceil() * sample;
}

class TilingEngine {
  Map<int, List<Tile>> tileMap = {};

  int baseSampleSize = 1;
  List<int> sortedKeys = [];

  void initialiseTileMap({
    required int sWidth,
    required int sHeight,
    required int maxTile,
    required int baseSampleSize,
  }) {
    dispose();
    this.baseSampleSize = baseSampleSize;

    for (var sample = baseSampleSize; sample >= 1; sample ~/= 2) {
      final w = tileSide(sWidth, sample, maxTile);
      final h = tileSide(sHeight, sample, maxTile);
      tileMap[sample] = [
        for (var top = 0; top < sHeight; top += h)
          for (var left = 0; left < sWidth; left += w)
            Tile(
              sRect: ui.Rect.fromLTRB(
                left.toDouble(),
                top.toDouble(),
                min(left + w, sWidth).toDouble(),
                min(top + h, sHeight).toDouble(),
              ),
              sampleSize: sample,
            ),
      ];
    }
    sortedKeys = tileMap.keys.toList()..sort((a, b) => b.compareTo(a));
  }

  void refreshRequiredTiles({
    required ui.Rect visible,
    required int targetSampleSize,
    required void Function(Tile tile) loadTile,
  }) {
    final window = visible.inflate(max(visible.width, visible.height) / 2);
    final covered = (tileMap[targetSampleSize] ?? const <Tile>[])
        .where((tile) => tile.sRect.overlaps(visible))
        .every((tile) => tile.image != null);

    for (final grid in tileMap.values) {
      for (final tile in grid) {
        final inLayer =
            tile.sampleSize == baseSampleSize ||
            tile.sampleSize == targetSampleSize;
        if (inLayer && tile.sRect.overlaps(window)) {
          tile.visible = true;
          if (!tile.loading && !tile.failed && tile.image == null) {
            loadTile(tile);
          }
        } else if (!inLayer && !covered && tile.image != null) {
          continue;
        } else {
          tile.visible = false;
          tile.dispose();
        }
      }
    }
  }

  void dispose() {
    for (final grid in tileMap.values) {
      for (final tile in grid) {
        tile.dispose();
      }
    }
    tileMap = {};
    sortedKeys = [];
  }
}
