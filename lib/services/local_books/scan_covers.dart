import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/archive_reader/providers/archive_reader_providers.dart';
import 'package:mangayomi/services/local_books/folder_listing.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/services/local_books/local_identity.dart';
import 'package:mangayomi/services/local_books/scan_run.dart';
import 'package:mangayomi/utils/manga_cover_actions.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path/path.dart' as p;
import 'package:mangayomi/utils/toast.dart';
import 'package:shiori/shiori.dart';

Future<bool> takeFolderCover(
  ScanRun run,
  Manga manga,
  ItemType itemType,
  List<Directory> subDirs,
  List<File> files,
) async {
  final imageFiles = files.where((f) => isLocalImageFile(f.path)).toList();
  final coverFile = findCoverFile(
    imageFiles,
    allowUnnamed: itemType != ItemType.novel,
  );
  Uint8List? coverBytes;
  String? coverTag;
  if (coverFile != null) {
    final folderStamp = await stampOf(coverFile.path);
    if (readFolderCover(
          hasCover: manga.hasOwnCover,
          coverStamp: manga.coverStamp,
          folderStamp: folderStamp,
        ) &&
        run.downloads.onDevice(coverFile.path)) {
      coverTag = folderCoverTag(folderStamp);
      try {
        coverBytes = await coverFile.readAsBytes();
        if (itemType == ItemType.manga &&
            await _isMostlyBlankWhiteImage(coverBytes)) {
          coverBytes = (await _firstPage(run, subDirs, files))?.bytes;
        }
      } catch (e) {
        botToast(
          localizedMessage((l10n) => l10n.error_reading_cover_image(e)),
          tone: ShioriToastTone.error,
          second: 4,
        );
      }
    }
  } else if (itemType == ItemType.manga && _takesFirstPage(manga)) {
    final page = await _firstPage(run, subDirs, files, have: manga.coverStamp);
    coverBytes = page?.bytes;
    coverTag = page?.tag;
  }

  final coverImage = await coverBytes?.fitCover();
  if (coverImage == null ||
      listEquals(manga.customCoverImage, coverImage) &&
          manga.coverStamp == coverTag) {
    return false;
  }
  manga
    ..customCoverImage = coverImage
    ..coverStamp = coverTag;
  return true;
}

Future<bool> takeArchiveCover(ScanRun run, Manga manga, File file) async {
  if (!_takesFirstPage(manga) || !run.downloads.onDevice(file.path)) {
    return false;
  }
  final page = await _firstPage(run, const [], [file], have: manga.coverStamp);
  final cover = await page?.bytes.fitCover();
  if (cover == null) return false;
  manga
    ..customCoverImage = cover
    ..coverStamp = page!.tag;
  return true;
}

bool _takesFirstPage(Manga manga) =>
    manga.coverStamp?.startsWith('derived') ?? !manga.hasOwnCover;

Future<({Uint8List bytes, String tag})?> _firstPage(
  ScanRun run,
  List<Directory> subDirs,
  List<File> files, {
  String? have,
}) async {
  final chapterDirs =
      subDirs.where((dir) => !dir.path.endsWith("_subtitles")).toList()
        ..sort((a, b) => compareFileNames(a.path, b.path));
  for (final dir in chapterDirs) {
    final imageFile = await firstImageIn(dir);
    if (imageFile == null) continue;
    if (!run.downloads.onDevice(imageFile.path)) return null;
    final tag = derivedCoverTag(
      p.basename(dir.path),
      await stampOf(imageFile.path),
    );
    if (tag == have) return null;
    try {
      return (bytes: await imageFile.readAsBytes(), tag: tag);
    } catch (e) {
      botToast(
        localizedMessage((l10n) => l10n.error_reading_chapter_cover_image(e)),
        tone: ShioriToastTone.error,
        second: 4,
      );
    }
  }

  final archives = files.where((file) => isArchiveFile(file.path)).toList()
    ..sort((a, b) => compareFileNames(a.path, b.path));
  for (final archive in archives) {
    if (!run.downloads.onDevice(archive.path)) return null;
    if (await run.books.known(archive.path)) continue;
    final tag = derivedCoverTag(
      p.basename(archive.path),
      await stampOf(archive.path),
    );
    if (tag == have) return null;
    try {
      final data = await run.ref.read(
        getArchivesDataFromFileProvider(archive.path).future,
      );
      run.books.readable(archive.path);
      return (bytes: data.$3, tag: tag);
    } catch (e) {
      AppLogger.log(
        '[local] cannot read a cover from ${archive.path}: $e',
        logLevel: LogLevel.error,
      );
      run.books.failed(archive.path, await stampOf(archive.path));
      run.coverError ??= e;
    }
  }
  return null;
}

Future<File?> firstImageIn(Directory dir) async {
  try {
    final entities = await listLocalDirectory(dir, logContext: 'firstImageIn');
    final imageFiles =
        (await localFiles(
            entities,
            logContext: 'firstImageIn',
          )).where((file) => isLocalImageFile(file.path)).toList()
          ..sort((a, b) => compareFileNames(a.path, b.path));
    return imageFiles.firstOrNull;
  } catch (e) {
    debugPrint(
      '[LocalLibraryScanner] firstImageIn failed: '
      'path=${dir.path}, error=$e',
    );
    return null;
  }
}

Future<bool> _isMostlyBlankWhiteImage(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 12,
      targetHeight: 12,
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    codec.dispose();
    if (byteData == null) return false;

    final data = byteData.buffer.asUint8List();
    var total = 0;
    var white = 0;
    for (var i = 0; i + 3 < data.length; i += 4) {
      total++;
      if (data[i] >= 250 &&
          data[i + 1] >= 250 &&
          data[i + 2] >= 250 &&
          data[i + 3] >= 250) {
        white++;
      }
    }
    return total > 0 && white / total > 0.95;
  } catch (_) {
    return false;
  }
}
