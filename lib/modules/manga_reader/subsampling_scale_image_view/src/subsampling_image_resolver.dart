import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';

String md5HashString(String input) {
  return md5.convert(utf8.encode(input)).toString();
}

Future<File?> findCachedImageFile(String url, String? cacheFolderName) async {
  try {
    return await CustomExtendedNetworkImageProvider.findCachedFile(
      url,
      cacheFolderName,
    );
  } catch (error, stack) {
    recordError(
      error,
      stack: stack,
      source: 'page_cache_lookup',
      level: LogLevel.warning,
    );
    return null;
  }
}

/// BMP because the native decoder only reads PNG on Android 11+
Future<Uint8List> decodeWithFlutterToBmp(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    try {
      final image = frame.image;
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgba == null) throw StateError('Could not read the image\'s pixels');
      return await _bmp(rgba.buffer.asUint8List(), image.width, image.height);
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Future<Uint8List> _bmp(Uint8List rgba, int width, int height) =>
    Isolate.run(() {
      const header = 54;
      final file = Uint8List(header + rgba.length);
      ByteData.sublistView(file)
        ..setUint16(0, 0x4D42, Endian.little)
        ..setUint32(2, file.length, Endian.little)
        ..setUint32(10, header, Endian.little)
        ..setUint32(14, 40, Endian.little)
        ..setInt32(18, width, Endian.little)
        ..setInt32(22, -height, Endian.little)
        ..setUint16(26, 1, Endian.little)
        ..setUint16(28, 32, Endian.little);
      for (var i = 0; i < rgba.length; i += 4) {
        final to = header + i;
        file[to] = rgba[i + 2];
        file[to + 1] = rgba[i + 1];
        file[to + 2] = rgba[i];
        file[to + 3] = rgba[i + 3];
      }
      return file;
    });

Future<String?> convertWithFlutterToBmp(String path) async {
  final source = File(path);
  final stat = await source.stat();
  final key = md5HashString(
    '$path:${stat.size}:${stat.modified.millisecondsSinceEpoch}',
  );
  final target = await cacheImageBytesToTempFile(
    baseName: 'ssiv_flutter_$key',
    extension: '.bmp',
    bytesProvider: () async =>
        decodeWithFlutterToBmp(await source.readAsBytes()),
  );
  return target.path;
}

Future<String?> pathForRetry(
  ImageProvider<Object> provider,
  String? path,
) async {
  if (provider is CustomExtendedNetworkImageProvider) {
    await provider.dropBrokenFile();
  }
  return path != null && await File(path).exists() ? path : null;
}

Future<(String?, String?, String?)> tryResolveFastPathProvider(
  ImageProvider<Object> provider,
) async {
  if (provider is FileImage) return (provider.file.path, null, null);
  if (provider is! CustomExtendedNetworkImageProvider) {
    return (null, null, null);
  }
  final url = provider.url;
  final folder = provider.imageCacheFolderName;
  final cached = await findCachedImageFile(url, folder);
  return (cached?.path, url, folder);
}

Future<File> encodeLoadedUiImageToTempFile(
  ui.Image loadedImage,
  int cacheKey,
) async {
  return cacheImageBytesToTempFile(
    baseName: 'ssiv_cache_$cacheKey',
    extension: '.png',
    bytesProvider: () async {
      final byteData = await loadedImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (byteData == null) {
        throw Exception('Failed to convert image to PNG bytes');
      }
      return byteData.buffer.asUint8List();
    },
  );
}

class PageFileLoad {
  ImageStream? _stream;
  ImageStreamListener? _listener;

  void cancel() {
    final stream = _stream, listener = _listener;
    if (stream == null || listener == null) return;
    stream.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  Future<String?> load(
    ImageProvider<Object> provider, {
    required String? url,
    required String? folder,
    required ValueChanged<ImageChunkEvent> onChunk,
    required bool Function() wanted,
  }) async {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) {
        if (completer.isCompleted) return info.dispose();
        completer.complete(info.image);
      },
      onError: (error, stack) {
        if (!completer.isCompleted) {
          completer.completeError(error, stack ?? StackTrace.empty);
        }
      },
      onChunk: onChunk,
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);

    final image = await completer.future;
    cancel();
    try {
      if (!wanted()) return null;
      final cached = url == null
          ? null
          : await findCachedImageFile(url, folder);
      final file =
          cached ??
          await encodeLoadedUiImageToTempFile(image, provider.hashCode.abs());
      return file.path;
    } finally {
      image.dispose();
    }
  }
}
