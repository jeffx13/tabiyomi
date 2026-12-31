import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' show Request;
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/modules/title/providers/export_metadata.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/download_manager/download_live.dart';
import 'package:mangayomi/services/download_manager/m3u8/models/download.dart';
import 'package:mangayomi/services/download_manager/m_downloader.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/http/request_headers.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:path/path.dart' as p;

class DownloadPlace {
  DownloadPlace._({
    required this.chapter,
    required this.manga,
    required this.mangaDirectory,
    required this.chapterDirectory,
    required this.name,
    required this.namedById,
    required this.headers,
    required this.storage,
  });

  final Chapter chapter;
  final Manga manga;
  final Directory mangaDirectory;

  final Directory chapterDirectory;

  final String name;

  final bool namedById;

  final Map<String, String>? headers;

  final StorageProvider storage;

  static Future<DownloadPlace> of(Ref ref, Chapter chapter) async {
    final storage = StorageProvider();
    await storage.requestPermission();
    final manga = chapter.manga.value!;
    final mangaDirectory = (await storage.getMangaMainDirectory(chapter))!;
    await storage.createDirectorySafely(mangaDirectory.path);
    final headers = (manga.isLocalArchive ?? false)
        ? null
        : ref.read(
            headersProvider(
              source: manga.source!,
              lang: manga.lang!,
              sourceId: manga.sourceId,
            ),
          );
    await exportMangaMetadata(
      manga: manga,
      directory: mangaDirectory,
      headers: headers,
      onlyIfMissing: true,
      // A slow remote cover must not hold the download slot
      fetchCover: false,
    );
    // Stored so a retry or resume keeps the same file name
    final record = downloadRepository.getById(chapter.id!);
    if (record != null && record.namedById == null) {
      record.namedById = downloadNamedById(chapter);
      await downloadRepository.save(record);
    }
    final name = downloadName(chapter);
    final Directory chapterDirectory;
    if (manga.itemType == ItemType.anime) {
      chapterDirectory = Directory(p.join(mangaDirectory.path, name));
    } else {
      chapterDirectory = (await storage.getMangaChapterDirectory(
        chapter,
        mangaMainDirectory: mangaDirectory,
      ))!;
      await storage.createDirectorySafely(chapterDirectory.path);
    }
    return DownloadPlace._(
      chapter: chapter,
      manga: manga,
      mangaDirectory: mangaDirectory,
      chapterDirectory: chapterDirectory,
      name: name,
      namedById: record?.namedById ?? false,
      headers: headers,
      storage: storage,
    );
  }
}

abstract class ChapterDownload {
  ChapterDownload(
    this.ref,
    this.place, {
    required this.shouldStop,
    required this.stopped,
  });

  final Ref ref;
  final DownloadPlace place;

  final bool Function() shouldStop;

  final Future<bool> Function() stopped;

  Chapter get chapter => place.chapter;
  Manga get manga => place.manga;

  Future<void> prepare();

  Future<bool> fetch();

  Future<void> pack() async {}

  Future<void> _writes = Future.value();
  int _percent = -1;
  var _writtenAt = DateTime.fromMillisecondsSinceEpoch(0);
  var _toldAt = DateTime.fromMillisecondsSinceEpoch(0);

  static const _telling = Duration(milliseconds: 200);

  static const _writing = Duration(seconds: 5);

  Future<void> get written => _writes;

  void report(DownloadProgress progress) {
    final now = DateTime.now();
    if (!progress.isCompleted && now.difference(_toldAt) >= _telling) {
      _toldAt = now;
      noteDownloadProgress(chapter.id!, progress);
    }
    _writes = _writes.then((_) => setProgress(progress));
  }

  Future<void> setProgress(DownloadProgress progress) async {
    if (progress.isCompleted) await pack();
    final percent = progress.completed == 0 || progress.total == 0
        ? 0
        : (progress.completed / progress.total * 100).toInt();
    final now = DateTime.now();
    if (!progress.isCompleted &&
        (percent == _percent || now.difference(_writtenAt) < _writing)) {
      return;
    }
    _percent = percent;
    _writtenAt = now;
    if (progress.total != 0) {
      await downloadRepository.change(
        chapter.id!,
        (record) => record
          ..succeeded = percent
          ..total = 100
          ..failed = 0
          ..isDownload = progress.isCompleted,
      );
    }
  }

  Future<void> finish() =>
      setProgress(DownloadProgress(1, 1, manga.itemType, isCompleted: true));

  Future<void> fetchFiles(
    List<PageUrl> files, {
    int kept = 0,
    List<Track>? subtitles,
    Map<String, String>? subtitleHeaders,
  }) async {
    await MDownloader(
      chapter: chapter,
      pageUrls: files,
      subtitles: subtitles,
      headers: subtitleHeaders,
      subDownloadDir: place.chapterDirectory.path,
      shouldStop: shouldStop,
    ).download(
      (progress) => report(
        DownloadProgress(
          kept + progress.completed,
          kept + progress.total,
          manga.itemType,
          isCompleted: progress.isCompleted,
          bytes: progress.bytes,
          totalBytes: progress.totalBytes,
        ),
      ),
    );
    await written;
  }

  Future<void> keepOutOfGallery() async {
    final downloads = (await place.storage.getDirectory())!;
    await place.storage.createDirectorySafely(downloads.path);
    final mark = File(p.join(downloads.path, '.nomedia'));
    if (isAndroid && !await mark.exists()) await mark.create();
  }
}

Future<PageUrl> requestOf(
  String url,
  Map<String, String> headers, {
  required String fileName,
}) async {
  final request = Request('GET', Uri.parse(url))..headers.addAll(headers);
  dressRequest(request);
  return PageUrl(url, headers: Map.of(request.headers), fileName: fileName);
}
