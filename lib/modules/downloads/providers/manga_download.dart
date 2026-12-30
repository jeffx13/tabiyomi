import 'dart:collection';
import 'dart:io';

import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/modules/downloads/providers/chapter_download.dart';
import 'package:mangayomi/modules/downloads/providers/convert_to_cbz.dart';
import 'package:mangayomi/modules/title/providers/export_metadata.dart';
import 'package:mangayomi/providers/downloads_state_provider.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/m3u8/models/download.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/reader/page_picture.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:path/path.dart' as p;

class MangaDownload extends ChapterDownload {
  MangaDownload(
    super.ref,
    super.place, {
    required super.shouldStop,
    required super.stopped,
  });

  List<PageUrl> _pages = const [];

  String get _directory => place.chapterDirectory.path;

  @override
  Future<void> prepare() async {
    final value = await ref.read(
      getChapterPagesProvider(chapter: chapter).future,
    );
    if (value.pageUrls.isEmpty) {
      throw localizedMessage((l10n) => l10n.no_pages_available);
    }
    _pages = value.pageUrls;
  }

  @override
  Future<bool> fetch() async {
    final missing = <PageUrl>[];
    if (!await _packedBefore()) {
      final own = <(String, PageUrl)>[];
      await keepOutOfGallery();
      final headers = ref.read(
        headersProvider(
          source: manga.source!,
          lang: manga.lang!,
          sourceId: manga.sourceId,
        ),
      );
      for (var index = 0; index < _pages.length; index++) {
        var existing = findDownloadedPageFile(place.chapterDirectory, index);
        if (existing != null && existing.lengthSync() == 0) {
          existing.deleteSync();
          existing = null;
        }
        if (existing != null) continue;
        final page = _pages[index];
        // No extension yet, it is only known from the response
        final fileName = p.join(_directory, padIndex(index));
        if (page.forSource != null || page.url.startsWith('data:')) {
          own.add((fileName, page));
          continue;
        }
        missing.add(
          await requestOf(page.url.trim(), {
            ...headers,
            ...?page.headers,
          }, fileName: fileName),
        );
      }
      await _fetchHere(
        own,
        headers,
        done: _pages.length - missing.length - own.length,
      );
    }
    if (missing.isEmpty) {
      await finish();
    } else {
      await fetchFiles(missing, kept: _pages.length - missing.length);
    }
    return true;
  }

  Future<void> _fetchHere(
    List<(String, PageUrl)> pages,
    Map<String, String> headers, {
    required int done,
  }) async {
    final queue = Queue.of(pages);
    Future<void> next() async {
      try {
        while (queue.isNotEmpty) {
          if (shouldStop()) throw const DownloadCancelledException();
          final (fileName, page) = queue.removeFirst();
          final picture = pagePicture(
            page,
            manga,
            headers: headers,
            cache: false,
          );
          await savePageFile(fileName, (await picture.getNetworkImageData())!);
          report(DownloadProgress(++done, _pages.length, manga.itemType));
        }
      } catch (_) {
        queue.clear();
        rethrow;
      }
    }

    await Future.wait([for (var i = 0; i < 3; i++) next()]);
  }

  Future<bool> _packedBefore() async {
    File cbz(String name) =>
        File(p.join(place.mangaDirectory.path, '$name.cbz'));
    return (!place.namedById && await cbz('${chapter.name}').exists() ||
            await cbz(place.name).exists()) &&
        ref.read(saveAsCBZArchiveStateProvider);
  }

  @override
  Future<void> pack() async {
    await _takeCover();
    if (!ref.read(saveAsCBZArchiveStateProvider)) return;
    try {
      final (_, number) = ChapterRecognition().seasonAndNumberOf(
        manga.name!,
        chapter,
      );
      await ref.read(
        convertToCBZProvider(
          _directory,
          place.mangaDirectory.path,
          place.name,
          List.generate(
            _pages.length,
            (index) => p.join(_directory, padIndex(index)),
          ),
          comicInfo: ComicInfoData(
            title: chapter.name,
            series: manga.name,
            number: number == null ? null : chapterNumberText(number),
            writer: manga.author,
            penciller: manga.artist,
            summary: manga.description,
            genre: manga.genre?.join(', '),
            translator: chapter.scanlator,
            publishingStatusStr: manga.status.name,
          ),
        ).future,
      );
    } catch (error) {
      botToast(localizedMessage((l10n) => l10n.failed_to_create_cbz(error)));
    }
  }

  Future<void> _takeCover() async {
    if (findMangaCoverFile(place.mangaDirectory) != null) return;
    if (!await place.chapterDirectory.exists()) return;
    final images = [
      await for (final entity in place.chapterDirectory.list())
        if (entity is File && isRecognizedImageFile(entity.path)) entity,
    ]..sort((a, b) => a.path.compareTo(b.path));
    if (images.isEmpty) return;
    await exportMangaCoverFromFile(
      directory: place.mangaDirectory,
      imageFile: images.first,
      onlyIfMissing: true,
      fromPage: true,
    );
  }
}
