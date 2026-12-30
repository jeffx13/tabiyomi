import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:mangayomi/utils/avif.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';
import 'package:mangayomi/utils/whole_file.dart';
import 'package:path/path.dart' as p;

const List<String> knownPageImageExtensions = [
  '.jpg',
  '.png',
  '.webp',
  '.gif',
  '.avif',
];

const List<String> recognizedImageExtensions = [
  ...knownPageImageExtensions,
  '.jpeg',
];

bool isRecognizedImageFile(String path) {
  return recognizedImageExtensions.contains(p.extension(path).toLowerCase());
}

String detectImageExtension(Uint8List bytes) {
  if (isJpegImage(bytes)) return knownPageImageExtensions[0];
  if (isPngImage(bytes)) return knownPageImageExtensions[1];
  if (isWebpImage(bytes)) return knownPageImageExtensions[2];
  if (isGifImage(bytes)) return knownPageImageExtensions[3];
  if (isAvifImage(bytes)) return knownPageImageExtensions[4];
  return knownPageImageExtensions[0];
}

Future<void> savePageFile(String name, Uint8List bytes) =>
    File(p.setExtension(name, detectImageExtension(bytes))).writeWhole(bytes);

String imageMimeType(Uint8List bytes) => switch (detectImageExtension(bytes)) {
  '.png' => 'image/png',
  '.webp' => 'image/webp',
  '.gif' => 'image/gif',
  '.avif' => 'image/avif',
  _ => 'image/jpeg',
};

bool isKnownImage(Uint8List bytes) =>
    isJpegImage(bytes) ||
    isPngImage(bytes) ||
    isWebpImage(bytes) ||
    isGifImage(bytes) ||
    isAvifImage(bytes);

Future<bool> writeImageCacheFile(File file, Uint8List bytes) async {
  if (!isKnownImage(bytes)) return false;
  final partial = File('${file.path}.part');
  await partial.writeAsBytes(bytes);
  await partial.rename(file.path);
  return true;
}

Future<bool> isValidImageCacheFile(File file) async {
  final reader = await file.open();
  try {
    if (isKnownImage(await reader.read(64))) return true;
  } finally {
    await reader.close();
  }
  try {
    await file.delete();
  } catch (_) {}
  return false;
}

bool isNotPageImage(Uint8List bytes) {
  if (bytes.isEmpty) return true;
  if (isJpegImage(bytes) ||
      isPngImage(bytes) ||
      isWebpImage(bytes) ||
      isGifImage(bytes) ||
      isAvifImage(bytes)) {
    return false;
  }
  return bytes
      .take(256)
      .every((b) => b == 9 || b == 10 || b == 13 || (b >= 32 && b < 127));
}

bool isCutPicture(Uint8List bytes) {
  if (isJpegImage(bytes)) {
    // Skip headers by length, a thumbnail inside has its own end marker
    var i = 2;
    while (i + 4 <= bytes.length) {
      if (bytes[i] != 0xFF) return false;
      final marker = bytes[i + 1];
      if (marker == 0xD9) return false;
      if (marker == 0xFF) {
        i++;
        continue;
      }
      final next = i + 2 + (bytes[i + 2] << 8 | bytes[i + 3]);
      if (marker == 0xDA) {
        for (var j = next; j + 1 < bytes.length; j++) {
          if (bytes[j] == 0xFF && bytes[j + 1] == 0xD9) return false;
        }
        return true;
      }
      i = next;
    }
    return true;
  }
  if (isPngImage(bytes)) {
    final data = ByteData.sublistView(bytes);
    var i = 8;
    while (i + 12 <= bytes.length) {
      if (data.getUint32(i + 4) == 0x49454E44) return false;
      i += 12 + data.getUint32(i);
    }
    return true;
  }
  return false;
}

String mimeTypeForImageExtension(String extension) {
  return switch (extension.toLowerCase()) {
    '.png' => 'image/png',
    '.webp' => 'image/webp',
    '.gif' => 'image/gif',
    '.avif' => 'image/avif',
    _ => 'image/jpeg',
  };
}

bool isJpegImage(Uint8List bytes) {
  return bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF;
}

bool isPngImage(Uint8List bytes) {
  return bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A;
}

bool isWebpImage(Uint8List bytes) {
  return bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50;
}

bool isGifImage(Uint8List bytes) {
  return bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      (bytes[4] == 0x37 || bytes[4] == 0x39) &&
      bytes[5] == 0x61;
}

bool isAnimatedImage(Uint8List header) =>
    isGifImage(header) ||
    header.length > 20 &&
        String.fromCharCodes(header, 0, 4) == 'RIFF' &&
        String.fromCharCodes(header, 8, 16) == 'WEBPVP8X' &&
        header[20] & 0x02 != 0;

bool isAnimatedFile(String path) {
  try {
    final file = File(path).openSync();
    try {
      return isAnimatedImage(file.readSync(21));
    } finally {
      file.closeSync();
    }
  } on FileSystemException {
    return false;
  }
}

File? findMangaCoverFile(Directory directory) {
  for (final ext in knownPageImageExtensions) {
    final file = File(p.join(directory.path, 'cover$ext'));
    if (file.existsSync()) return file;
  }
  return null;
}

Directory pageTempDirectory() =>
    Directory(p.join(Directory.systemTemp.path, 'tabiyomi_page_tmp'));

final _pageTempWrites = <String, Future<File>>{};
var _pageTempCounter = 0;

Future<File> cacheImageBytesToTempFile({
  Directory? directory,
  required String baseName,
  required String extension,
  required FutureOr<Uint8List> Function() bytesProvider,
}) {
  final file = File(
    p.join((directory ?? pageTempDirectory()).path, '$baseName$extension'),
  );
  return _pageTempWrites[file.path] ??= () async {
    try {
      if (!await file.exists()) {
        final bytes = await bytesProvider();
        await file.parent.create(recursive: true);
        final part = File('${file.path}.${_pageTempCounter++}.part');
        await part.writeAsBytes(bytes, flush: true);
        await part.rename(file.path);
      }
      return file;
    } finally {
      unawaited(_pageTempWrites.remove(file.path));
    }
  }();
}

File? findDownloadedPageFile(Directory directory, int index) {
  final base = padIndex(index);
  for (final ext in knownPageImageExtensions) {
    final file = File(p.join(directory.path, '$base$ext'));
    if (file.existsSync()) return file;
  }
  return null;
}

Future<Map<String, File>> filesByName(Directory directory) async {
  if (!await directory.exists()) return const {};
  return {
    await for (final file in directory.list())
      if (file is File) p.basename(file.path): file,
  };
}

File? pageFileAmong(Map<String, File> files, int index) {
  final base = padIndex(index);
  for (final ext in knownPageImageExtensions) {
    if (files['$base$ext'] case final file?) return file;
  }
  return null;
}
