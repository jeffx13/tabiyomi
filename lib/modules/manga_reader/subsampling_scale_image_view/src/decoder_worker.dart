import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' show decodeJpgExif;

import 'package:mangayomi/modules/manga_reader/subsampling_scale_image_view/src/ffi_image_decoder.dart';
import 'package:mangayomi/modules/manga_reader/subsampling_scale_image_view/src/native_decoder.dart';
import 'package:mangayomi/services/reader/page_ground.dart';

typedef _Open = ({
  Pointer<Opaque> context,
  int width,
  int height,
  int turn,
  String stamp,
});

int _turnOf(String path) {
  // Android's decoder already applies the EXIF rotation
  if (Platform.isAndroid) return 1;
  final file = File(path).openSync();
  try {
    final turn = decodeJpgExif(file.readSync(70000))?.imageIfd.orientation;
    return turn != null && turn >= 1 && turn <= 8 ? turn : 1;
  } catch (_) {
    return 1;
  } finally {
    file.closeSync();
  }
}

bool _decodePart(
  _Open picture,
  int left,
  int top,
  int right,
  int bottom,
  int sample,
  Pointer<Uint8> out,
) {
  final (:context, width: fullWidth, height: fullHeight, :turn, stamp: _) =
      picture;
  if (turn == 1) {
    return nativeDecodeRegion(context, left, top, right, bottom, sample, out);
  }
  final aside = turn >= 5;
  final backAcross = const [2, 3, 7, 8].contains(turn);
  final backDown = const [3, 4, 6, 7].contains(turn);
  var (x0, x1) = aside ? (top, bottom) : (left, right);
  var (y0, y1) = aside ? (left, right) : (top, bottom);
  final (storedWidth, storedHeight) = aside
      ? (fullHeight, fullWidth)
      : (fullWidth, fullHeight);
  if (backAcross) (x0, x1) = (storedWidth - x1, storedWidth - x0);
  if (backDown) (y0, y1) = (storedHeight - y1, storedHeight - y0);

  final width = (right - left) ~/ sample;
  final height = (bottom - top) ~/ sample;
  final (row, rows) = aside ? (height, width) : (width, height);
  final stored = calloc<Uint32>(width * height);
  try {
    if (!nativeDecodeRegion(context, x0, y0, x1, y1, sample, stored.cast())) {
      return false;
    }
    final from = stored.asTypedList(width * height);
    final to = out.cast<Uint32>().asTypedList(width * height);
    final alongRow = backAcross ? -1 : 1;
    final alongColumn = backDown ? -row : row;
    final (across, down) = aside
        ? (alongColumn, alongRow)
        : (alongRow, alongColumn);
    final start =
        (backAcross ? row - 1 : 0) + (backDown ? (rows - 1) * row : 0);
    for (var y = 0, i = 0; y < height; y++) {
      for (var x = 0, at = start + y * down; x < width; x++, at += across) {
        to[i++] = from[at];
      }
    }
    return true;
  } finally {
    calloc.free(stored);
  }
}

class _OpenPictures {
  static const _maxPictures = 5;
  static const _maxBytes = 128 * 1024 * 1024;

  final _open = <String, _Open>{};

  void close(String key) {
    final picture = _open.remove(key);
    if (picture != null) nativeFreeDecoder(picture.context);
  }

  void clear() {
    for (final key in _open.keys.toList()) {
      close(key);
    }
  }

  _Open? of(String key, DecodeParams params) {
    // A retry rewrites the same path, don't reuse old pixels
    final stat = FileStat.statSync(params.filePath);
    final stamp = "${stat.size}_${stat.modified.microsecondsSinceEpoch}";
    final held = _open.remove(key);
    if (held != null && held.stamp == stamp) return _open[key] = held;
    if (held != null) nativeFreeDecoder(held.context);
    if (_open.length >= _maxPictures) close(_open.keys.first);

    final Pointer<Utf8> pathPtr = params.filePath.toNativeUtf8();
    final Pointer<Int32> wPtr = calloc<Int32>();
    final Pointer<Int32> hPtr = calloc<Int32>();
    try {
      final context = nativeInitDecoder(
        pathPtr,
        params.cropBorders,
        wPtr,
        hPtr,
      );
      if (context.address == 0) return null;
      final turn = _turnOf(params.filePath);
      final picture = (
        context: context,
        width: turn >= 5 ? hPtr.value : wPtr.value,
        height: turn >= 5 ? wPtr.value : hPtr.value,
        turn: turn,
        stamp: stamp,
      );
      _open[key] = picture;
      _closeOverBudget(keep: key);
      return picture;
    } finally {
      calloc.free(pathPtr);
      calloc.free(wPtr);
      calloc.free(hPtr);
    }
  }

  void _closeOverBudget({required String keep}) {
    var bytes = 0;
    for (final picture in _open.values) {
      bytes += picture.width * picture.height * 4;
    }
    for (final key in _open.keys.toList()) {
      if (bytes <= _maxBytes || key == keep) break;
      final picture = _open[key]!;
      bytes -= picture.width * picture.height * 4;
      close(key);
    }
  }
}

Future<void> decoderWorker(SendPort mainSendPort) async {
  final receivePort = ReceivePort();
  mainSendPort.send(receivePort.sendPort);
  final pictures = _OpenPictures();

  Future<void> serve(
    Map<String, dynamic> message,
    SendPort responsePort,
  ) async {
    final action = message['action'] as String?;
    final params = message['params'] as DecodeParams;
    final key = "${params.filePath}_${params.cropBorders}";

    final _Open? picture;
    try {
      picture = pictures.of(key, params);
    } catch (e) {
      responsePort.send({
        'success': false,
        'error': "Error initializing FFI decoder: $e",
      });
      return;
    }
    if (picture == null) {
      responsePort.send({
        'success': false,
        'error': "Failed to initialize decoder for file: ${params.filePath}",
      });
      return;
    }
    final (context: _, width: imgWidth, height: imgHeight, turn: _, stamp: _) =
        picture;

    if (action == 'getDimensions') {
      responsePort.send({
        'success': true,
        'width': imgWidth,
        'height': imgHeight,
      });
      return;
    }

    if (action == 'ground') {
      final whole = params.right == 0;
      final left = whole ? 0 : params.left.clamp(0, imgWidth);
      final top = whole ? 0 : params.top.clamp(0, imgHeight);
      final right = whole ? imgWidth : params.right.clamp(left, imgWidth);
      final bottom = whole ? imgHeight : params.bottom.clamp(top, imgHeight);
      final sample = max(1, (right - left) ~/ 200);
      final width = (right - left) ~/ sample;
      final height = (bottom - top) ~/ sample;
      if (width > 0 && height > 0) {
        final pixels = calloc<Uint8>(width * height * 4);
        try {
          if (_decodePart(picture, left, top, right, bottom, sample, pixels)) {
            responsePort.send({
              'success': true,
              'ground': choosePageGround(
                pixels.asTypedList(width * height * 4),
                width,
                height,
              ),
            });
            return;
          }
        } finally {
          calloc.free(pixels);
          if (message['keep'] == false) pictures.close(key);
        }
      }
      responsePort.send({'success': false, 'error': 'No ground for $key'});
      return;
    }

    final int rectWidth = params.right - params.left;
    final int rectHeight = params.bottom - params.top;
    final int destWidth = rectWidth ~/ params.sampleSize;
    final int destHeight = rectHeight ~/ params.sampleSize;
    if (destWidth <= 0 || destHeight <= 0) {
      responsePort.send({
        'success': false,
        'error': 'Empty region ${params.filePath}',
      });
      return;
    }
    final int bufferSize = destWidth * destHeight * 4;

    final Pointer<Uint8> rgbaBuffer = calloc<Uint8>(bufferSize);

    try {
      final bool success = _decodePart(
        picture,
        params.left,
        params.top,
        params.right,
        params.bottom,
        params.sampleSize,
        rgbaBuffer,
      );

      if (!success) {
        calloc.free(rgbaBuffer);
        responsePort.send({'error': "Region decoding failed."});
        return;
      }

      responsePort.send({
        'success': true,
        'pointerAddress': rgbaBuffer.address,
        'width': imgWidth,
        'height': imgHeight,
      });
    } catch (e) {
      calloc.free(rgbaBuffer);
      responsePort.send({'success': false, 'error': "FFI error: $e"});
    }
  }

  receivePort.listen((message) async {
    if (message is Map<String, dynamic>) {
      final responsePort = message['responsePort'] as SendPort;
      // An uncaught error kills the isolate and leaves every job unanswered
      try {
        await serve(message, responsePort);
      } catch (e) {
        responsePort.send({'success': false, 'error': 'FFI error: $e'});
      }
    } else if (message == 'clear') {
      pictures.clear();
    } else if (message == 'dispose') {
      pictures.clear();
      receivePort.close();
    }
  });
}
