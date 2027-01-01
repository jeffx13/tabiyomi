import 'dart:io';
import 'dart:isolate';

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show InAppWebViewController;
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/txt_book.dart';
import 'package:mangayomi/services/torrent_server.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'storage_usage.g.dart';

typedef StorageUsage = ({
  int downloads,
  int own,
  int cache,
  int library,
  int rest,

  bool ownAreBooks,
});

@riverpod
Future<StorageUsage> storageUsage(Ref ref) async {
  final storage = StorageProvider();
  final home = (await storage.getDefaultDirectory())!.path;
  final downloads = [
    for (final folder in await _downloadFolders())
      p.join(folder.path, 'downloads'),
  ];
  final own = [?(await getLocalLibrary())?.path, p.join(home, 'imports')];
  final cache = [
    (await getApplicationCacheDirectory()).path,
    ...await _cachePlaces(),
    ...await _temporaryFolders(),
    p.join(home, 'torrents'),
  ];
  final library = [?(await storage.getDatabaseDirectory())?.path];
  final all = [home, (await getApplicationSupportDirectory()).path];
  return Isolate.run(() {
    final (ownBytes, ownFiles) = _filesIn(own);
    return (
      downloads: _filesIn(downloads).$1,
      own: ownBytes,
      cache: _filesIn(cache).$1,
      library: _filesIn(library).$1,
      rest: _filesIn(
        all,
        without: [...downloads, ...own, ...cache, ...library],
      ).$1,
      ownAreBooks: !ownFiles.any(
        (name) => isArchiveFile(name) || isVideoFile(name),
      ),
    );
  });
}

(int bytes, List<String> names) _filesIn(
  List<String> folders, {
  List<String> without = const [],
}) {
  var bytes = 0;
  final names = <String>[];
  final seen = {for (final path in without) p.canonicalize(path)};
  void count(File file) {
    if (!seen.add(p.canonicalize(file.path))) return;
    try {
      bytes += file.lengthSync();
      names.add(p.basename(file.path));
    } on FileSystemException catch (_) {}
  }

  void look(Directory folder) {
    if (!seen.add(p.canonicalize(folder.path))) return;
    final List<FileSystemEntity> entries;
    try {
      entries = folder.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final entry in entries) {
      if (entry is Directory) {
        look(entry);
      } else if (entry is File) {
        count(entry);
      }
    }
  }

  for (final path in folders) {
    FileSystemEntity.isFileSync(path)
        ? count(File(path))
        : look(Directory(path));
  }
  return (bytes, names);
}

Future<List<String>> _cachePlaces() async {
  final cache = (await getApplicationCacheDirectory()).path;
  final support = (await getApplicationSupportDirectory()).path;
  return [
    for (final name in const [
      'cacheimagemanga',
      ChapterCache.cacheFolderName,
      'cacheimagecover',
      'source_books',
      'subtitles_found',
      'kitsunekko.html',
      'episode_info',
      'filler',
      'airing_times.json',
      'bangumi_names.json',
      'bangumi_episodes.json',
    ])
      p.join(cache, name),
    for (final name in const [
      'skip_times',
      'title_scores.json',
      'openrouter_models.json',
      'arena_votes.json',
    ])
      p.join(support, name),
    pageTempDirectory().path,
  ];
}

/// May be in use by an open chapter
Future<List<String>> _temporaryFolders() async => [
  (await archivePagesFolder()).path,
  for (final name in const [txtBooksFolder, 'azure_speech'])
    p.join((await getApplicationCacheDirectory()).path, name),
  // Same names as ios/Runner/OpenedFiles.swift
  if (Platform.isIOS)
    for (final name in const ['Opened', 'Played'])
      p.join(Directory.systemTemp.path, name),
];

Future<void> clearCache({required bool readingAloud}) async {
  final open = readingAloud || chapterRepository.openIds().isNotEmpty;
  for (final path in [
    ...await _cachePlaces(),
    if (!open) ...await _temporaryFolders(),
  ]) {
    try {
      if (await FileSystemEntity.isFile(path)) {
        await File(path).delete();
        continue;
      }
      await for (final entry in Directory(path).list(followLinks: false)) {
        try {
          await entry.delete(recursive: true);
        } on FileSystemException {
          // Windows can't delete an open file
        }
      }
    } on FileSystemException catch (_) {}
  }
  await MTorrentServer().sweepLeftovers();
  try {
    await InAppWebViewController.clearAllCache();
  } catch (_) {}
}

Future<List<Directory>> _downloadFolders() async {
  final storage = StorageProvider();
  final current = await storage.getDirectory();
  return [
    ?current,
    for (final earlier in await storage.getEarlierDownloadSettings())
      ?await storage.getDirectory(settings: earlier),
  ];
}

/// A folder the user chose may hold other files, only delete ours
Future<void> deleteAllDownloads() async {
  final ids = await downloadRepository.getAllIds();
  for (final chapter in chapterRepository.getAllByIds(ids)) {
    if (chapter == null || chapter.manga.value == null) continue;
    await chapter.deleteDownloadedFiles();
  }
  for (final id in await downloadRepository.getAllIds()) {
    await downloadRepository.delete(id);
  }
  final storage = StorageProvider();
  final own = [
    if ((settingsRepository.current.downloadLocation ?? '').isEmpty)
      ?await storage.getDirectory(),
    for (final earlier in await storage.getEarlierDownloadSettings())
      if ((earlier.downloadLocation ?? '').isEmpty)
        ?await storage.getDirectory(settings: earlier),
  ];
  for (final root in own) {
    for (final kind in const ['Manga', 'Anime', 'Novel']) {
      try {
        await Directory('${root.path}/downloads/$kind').delete(recursive: true);
      } catch (_) {}
    }
  }
}
