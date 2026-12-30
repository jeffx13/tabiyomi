import 'dart:io';

import 'package:extended_image_library/extended_image_library.dart'
    show keyToMd5;
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/services/source_workers.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/archive_reader/providers/archive_reader_providers.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/utils.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'get_chapter_pages.g.dart';

class SourceNotInstalled implements Exception {
  const SourceNotInstalled();

  @override
  String toString() => localizedMessage((l) => l.source_not_installed);
}

class GetChapterPagesModel {
  Directory? path;
  List<PageUrl> pageUrls = [];
  List<bool> isLocaleList = [];

  List<String?> localImagePaths = [];
  List<UChapDataPreload> uChapDataPreload;

  DateTime? listedAt;
  GetChapterPagesModel({
    required this.path,
    required this.pageUrls,
    required this.isLocaleList,
    required this.uChapDataPreload,
    required this.localImagePaths,
    this.listedAt,
  });
}

Future<Directory> archivePagesFolder() async =>
    Directory(p.join((await getTemporaryDirectory()).path, 'archive_pages'));

Future<Directory> _archivePagesRoot() async =>
    Directory(p.join((await archivePagesFolder()).path, 'live'));

Future<void>? _settingAside;

Future<void> setAsideArchivePages() => _settingAside = _setAside();

Future<void> _setAside() async {
  try {
    final live = await _archivePagesRoot();
    if (await live.exists()) {
      await live.rename(
        p.join(
          live.parent.path,
          'old-${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
    }
  } catch (_) {}
}

/// Windows never purges its temp folder
Future<void> clearArchivePages() async {
  await _settingAside;
  try {
    final all = (await _archivePagesRoot()).parent;
    if (!await all.exists()) return;
    await for (final entry in all.list()) {
      if (p.basename(entry.path) == 'live') continue;
      try {
        await entry.delete(recursive: true);
      } catch (_) {}
    }
  } catch (_) {}
}

Future<void> trimArchivePages() async {
  try {
    final live = await _archivePagesRoot();
    if (!await live.exists()) return;
    final unpacked = [
      await for (final entry in live.list())
        (entry, (await entry.stat()).modified),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    for (final (entry, _) in unpacked.skip(2)) {
      await entry.delete(recursive: true);
    }
  } catch (_) {}
}

Future<Directory> _archivePagesDirectory(String archivePath) async {
  await _settingAside;
  final stat = await FileStat.stat(archivePath);
  final key =
      '$archivePath|${stat.size}|${stat.modified.millisecondsSinceEpoch}';
  return Directory(p.join((await _archivePagesRoot()).path, keyToMd5(key)));
}

Future<List<PageUrl>?> _keptPages(Chapter chapter) async {
  final pages = await ChapterCache().getPageListFromCache(chapter, stale: true);
  for (final page in pages ?? const <PageUrl>[]) {
    final kept = await CustomExtendedNetworkImageProvider.findCachedFile(
      page.url,
      'cacheimagemanga',
    );
    if (kept != null) return pages;
  }
  return null;
}

@riverpod
Future<GetChapterPagesModel> getChapterPages(
  Ref ref, {
  required Chapter chapter,
}) async {
  final keepAlive = ref.keepAlive();
  try {
    Directory? path;
    List<PageUrl> pageUrls = [];
    List<bool> isLocaleList = [];
    final incognitoMode = ref.read(incognitoModeStateProvider);
    final storageProvider = StorageProvider();
    final mangaDirectory = await storageProvider.getMangaMainDirectory(chapter);
    path = await storageProvider.getMangaChapterDirectory(
      chapter,
      mangaMainDirectory: mangaDirectory,
    );

    bool pagesFromCache = false;
    final isLocal =
        (chapter.archivePath ?? '').isNotEmpty ||
        chapter.manga.value!.isLocalArchive!;
    final localPath = isLocal ? await bringLocalFile(chapter) : null;

    final downloaded = isLocal ? null : await findDownloadedChapter(chapter);
    if (downloaded?.pagesDirectory != null) path = downloaded!.pagesDirectory;
    if (!isLocal && downloaded == null) await chapter.forgetLostDownload();

    if (!chapter.manga.value!.isLocalArchive!) {
      final chapterCache = ChapterCache();
      final cachedPages = downloaded == null
          ? await chapterCache.getPageListFromCache(chapter)
          : null;

      if (cachedPages != null && cachedPages.isNotEmpty) {
        pagesFromCache = true;
        pageUrls = cachedPages;
      } else if (downloaded == null) {
        final source = getSource(
          chapter.manga.value!.lang!,
          chapter.manga.value!.source!,
          chapter.manga.value!.sourceId,
          installedOnly: true,
        );
        if (source == null) throw const SourceNotInstalled();
        (Object, StackTrace)? failure;
        try {
          pageUrls = await explainingSourceFailures(
            () => sourceWorkers.getPageList(
              source: source,
              url: chapter.url!,
              proxyServer: ref.read(androidProxyServerStateProvider),
            ),
            nothing: (pages) => pages.isEmpty,
          );
        } catch (error, stack) {
          failure = (error, stack);
        }
        if (pageUrls.isEmpty) {
          if (await _keptPages(chapter) case final kept?) {
            pageUrls = kept;
            pagesFromCache = true;
          } else if (failure case (final error, final stack)?) {
            Error.throwWithStackTrace(error, stack);
          }
        }
      }
    }

    final chapterModel = GetChapterPagesModel(
      path: path,
      pageUrls: pageUrls,
      isLocaleList: isLocaleList,
      uChapDataPreload: [],
      localImagePaths: <String?>[],
      listedAt: pagesFromCache
          ? await ChapterCache().listedAt(chapter)
          : DateTime.now(),
    );

    final archivePath = localPath ?? downloaded?.archive?.path;

    if (pageUrls.isNotEmpty || archivePath != null || downloaded != null) {
      if (archivePath != null) {
        final files = await Directory(archivePath).exists()
            ? await imageFolderPages(archivePath)
            : await unpackArchive(
                archivePath,
                await _archivePagesDirectory(archivePath),
              );
        chapterModel.localImagePaths.addAll(files);
        isLocaleList.addAll([for (final _ in files) true]);
      } else {
        final pageFiles = downloaded?.pageFiles ?? const <File>[];
        final pageCount = pageUrls.isNotEmpty
            ? pageUrls.length
            : pageFiles.length;
        final kept = path == null || pageFiles.length >= pageCount
            ? const <String, File>{}
            : await filesByName(path);
        for (var i = 0; i < pageCount; i++) {
          final file = i < pageFiles.length
              ? pageFiles[i]
              : pageFileAmong(kept, i);
          chapterModel.localImagePaths.add(file?.path);
          isLocaleList.add(file != null);
        }
      }
      if (pageUrls.length > isLocaleList.length) {
        pageUrls.removeRange(isLocaleList.length, pageUrls.length);
      } else {
        for (var i = pageUrls.length; i < isLocaleList.length; i++) {
          pageUrls.add(PageUrl(""));
        }
      }
      if (!incognitoMode &&
          !pagesFromCache &&
          downloaded == null &&
          pageUrls.isNotEmpty) {
        await ChapterCache().putPageListToCache(chapter, pageUrls);
      }
      for (var i = 0; i < pageUrls.length; i++) {
        chapterModel.uChapDataPreload.add(
          UChapDataPreload(
            chapter,
            path,
            pageUrls[i],
            isLocaleList[i],
            i,
            chapterModel,
            i,
            localImagePath: i < chapterModel.localImagePaths.length
                ? chapterModel.localImagePaths[i]
                : null,
          ),
        );
      }
    }
    keepAlive.close();
    return chapterModel;
  } catch (e) {
    keepAlive.close();
    rethrow;
  }
}
