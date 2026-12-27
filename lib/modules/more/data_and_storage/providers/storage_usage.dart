import 'dart:io';
import 'dart:isolate';

import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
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
    ...await _cacheFolders(),
    ...await _temporaryFolders(),
    p.join(home, 'torrents'),
  ];
  final all = [
    home,
    (await getApplicationSupportDirectory()).path,
    (await getApplicationCacheDirectory()).path,
    ?(await storage.getDatabaseDirectory())?.path,
  ];
  return Isolate.run(() {
    final (ownBytes, ownFiles) = _filesIn(own);
    return (
      downloads: _filesIn(downloads).$1,
      own: ownBytes,
      cache: _filesIn(cache).$1,
      rest: _filesIn(all, without: [...downloads, ...own, ...cache]).$1,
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
        try {
          bytes += entry.lengthSync();
          names.add(p.basename(entry.path));
        } on FileSystemException catch (_) {}
      }
    }
  }

  folders.map(Directory.new).forEach(look);
  return (bytes, names);
}

Future<List<String>> _cacheFolders() async {
  final storage = StorageProvider();
  return [
    for (final name in const [
      'cacheimagemanga',
      ChapterCache.cacheFolderName,
      'cacheimagecover',
    ])
      (await storage.getCacheDirectory(name)).path,
    p.join((await storage.getDirectory())!.path, 'tmp'),
    pageTempDirectory().path,
  ];
}

/// May be in use by an open chapter
Future<List<String>> _temporaryFolders() async => [
  (await archivePagesFolder()).path,
  // Same names as ios/Runner/OpenedFiles.swift
  if (Platform.isIOS)
    for (final name in const ['Opened', 'Played'])
      p.join(Directory.systemTemp.path, name),
];

Future<void> clearCache() async {
  final open = chapterRepository.openIds().isNotEmpty;
  for (final path in [
    ...await _cacheFolders(),
    if (!open) ...await _temporaryFolders(),
  ]) {
    try {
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
