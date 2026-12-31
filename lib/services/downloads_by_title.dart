import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:collection/collection.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/reader/chapter_progress.dart';
import 'package:mangayomi/utils/chapter_order.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/whole_file.dart';
import 'package:path/path.dart' as p;

typedef DownloadedTitle = ({Manga manga, List<Chapter> chapters});

typedef FoundFile = ({String path, int bytes});

typedef TitleSearch = ({
  int? title,
  List<String> folders,
  Map<int, DownloadNames> chapters,
});

/// Skips local titles: their files are the user's own
List<DownloadedTitle> downloadedTitles({Set<int> open = const {}}) {
  final ids = [
    for (final record in downloadRepository.getCompleted())
      if (!isDownloadScheduled(record.id) && !open.contains(record.id))
        record.id!,
  ];
  return _byTitle(chapterRepository.getAllByIds(ids).nonNulls);
}

List<DownloadedTitle> _byTitle(Iterable<Chapter> chapters) {
  final byManga = groupBy(chapters, (c) => c.mangaId);
  final mangas = mangaRepository.getAllByIds([...byManga.keys.nonNulls]);
  return [
    for (final manga in mangas.nonNulls)
      if (!(manga.isLocalArchive ?? false))
        (
          manga: manga,
          chapters: ChapterOrder(manga.name ?? '', [
            for (final chapter in byManga[manga.id]!)
              chapter..manga.value = manga,
          ]).chapters,
        ),
  ];
}

List<Chapter> downloadsOf(Set<int> ids) => [
  for (final chapter in chapterRepository.getAllByIds([
    for (final record in downloadRepository.getAll()) record.id!,
  ]))
    if (ids.contains(chapter?.mangaId)) chapter!,
];

bool isDoneWith(Chapter chapter) =>
    !(chapter.isBookmarked ?? false) &&
    isFinished(chapter.manga.value!.itemType, chapter);

Future<List<TitleSearch>> searchesFor(List<DownloadedTitle> titles) async => [
  for (final (:manga, :chapters) in titles)
    (
      title: manga.id,
      folders: [
        for (final folder in await downloadDirectories(
          chapters.first..manga.value = manga,
        ))
          folder.path,
      ],
      chapters: _namesOf(manga, chapters),
    ),
];

Map<int, DownloadNames> _namesOf(Manga manga, List<Chapter> chapters) {
  final inFolder =
      chapters.any((c) => downloadRepository.getById(c.id!)?.namedById == null)
      ? chaptersInFolderOf(manga)
      : const <Chapter>[];
  return {
    for (final c in chapters) c.id!: downloadNames(c, inFolder: inFolder),
  };
}

Map<int, List<FoundFile>> findDownloadFiles(List<TitleSearch> searches) {
  final found = <int, List<FoundFile>>{};
  for (final search in searches) {
    final files = <String, List<int>>{};
    final folders = <String, List<int>>{};
    final segments = <String, int>{};
    for (final MapEntry(key: id, value: names) in search.chapters.entries) {
      found[id] = [];
      for (final name in names.files) {
        (files[_onDisk(name)] ??= []).add(id);
      }
      for (final name in names.folders) {
        (folders[_onDisk(name)] ??= []).add(id);
      }
      segments[names.segments] = id;
    }
    final segmentFolder = RegExp(r'^\.tmp_hls_\d+_');
    for (final folder in search.folders) {
      final List<FileSystemEntity> entries;
      try {
        entries = Directory(folder).listSync(followLinks: false);
      } on FileSystemException {
        continue;
      }
      for (final entry in entries) {
        final name = p.basename(entry.path);
        final ids = switch (entry) {
          File() => files[name],
          Directory() =>
            folders[name] ?? [?segments[segmentFolder.stringMatch(name)]],
          _ => null,
        };
        if (ids == null || ids.isEmpty) continue;
        final file = (path: entry.path, bytes: _sizeOf(entry));
        for (final id in ids) {
          found[id]!.add(file);
        }
      }
    }
  }
  return found;
}

/// Windows drops trailing dots and spaces from names
String _onDisk(String name) =>
    Platform.isWindows ? name.replaceAll(RegExp(r'[ .]+$'), '') : name;

int _sizeOf(FileSystemEntity entry) {
  try {
    if (entry is File) return entry.lengthSync();
    return (entry as Directory)
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .fold(0, (total, file) => total + file.lengthSync());
  } on FileSystemException {
    return 0;
  }
}

int downloadBytes(Iterable<List<FoundFile>> files) => {
  for (final list in files)
    for (final file in list) file.path: file.bytes,
}.values.sum;

Future<Map<int, List<FoundFile>>> measureDownloads(
  List<DownloadedTitle> titles,
) async => _findInBackground(await searchesFor(titles));

Future<Map<int, List<FoundFile>>> _findInBackground(
  List<TitleSearch> searches,
) => Isolate.run(() => findDownloadFiles(searches));

Future<void> _deleteInBackground(List<TitleSearch> searches) => Isolate.run(() {
  for (final list in findDownloadFiles(searches).values) {
    for (final file in list) {
      try {
        if (FileSystemEntity.isDirectorySync(file.path)) {
          Directory(file.path).deleteSync(recursive: true);
        } else {
          File(file.path).deleteSync();
        }
      } on FileSystemException {
      }
    }
  }
  for (final search in searches) {
    for (final folder in search.folders) {
      try {
        Directory(folder).deleteSync();
      } on FileSystemException {
      }
    }
  }
});

Map<int, DownloadNames> _stillGone(TitleSearch search) {
  final manga = search.title == null
      ? null
      : mangaRepository.findById(search.title!);
  final inFolder = manga == null
      ? const <Chapter>[]
      : chaptersInFolderOf(manga);
  final taken = {
    for (final chapter in inFolder)
      if (downloadRepository.getById(chapter.id!) != null)
        for (final names in [downloadNames(chapter, inFolder: inFolder)]) ...[
          ...names.files,
          ...names.folders,
        ],
  };
  List<String> free(List<String> names) => [
    for (final name in names)
      if (!taken.contains(name)) name,
  ];
  return {
    for (final MapEntry(key: id, value: names) in search.chapters.entries)
      if (downloadRepository.getById(id) == null)
        id: (
          files: free(names.files),
          folders: free(names.folders),
          segments: names.segments,
        ),
  };
}

class DownloadRemoval {
  DownloadRemoval._(this._removed, this._searches);

  static final _waiting = <DownloadRemoval>{};
  static File? _file;

  final List<(Download, Chapter)> _removed;
  final List<TitleSearch> _searches;
  bool _settled = false;

  static Future<void> resume(File file) async {
    _file = file;
    final DownloadRemoval left;
    try {
      left = DownloadRemoval._(const [], [
        for (final search in jsonDecode(file.readAsStringSync()) as List)
          (
            title: search['title'] as int?,
            folders: (search['folders'] as List).cast(),
            chapters: {
              for (final MapEntry(key: id, value: [files, folders, segments])
                  in (search['chapters'] as Map<String, dynamic>).entries)
                int.parse(id): (
                  files: (files as List).cast(),
                  folders: (folders as List).cast(),
                  segments: segments as String,
                ),
            },
          ),
      ]);
    } on PathNotFoundException {
      return;
    } catch (error) {
      AppLogger.log('pending removals: $error', logLevel: LogLevel.warning);
      return;
    }
    _waiting.add(left);
    await left.commit();
  }

  static void _keep() {
    final file = _file;
    if (file == null) return;
    try {
      if (_waiting.isEmpty) return file.deleteSync();
      file.writeWholeStringSync(
        jsonEncode([
          for (final removal in _waiting)
            for (final search in removal._searches)
              {
                'title': search.title,
                'folders': search.folders,
                'chapters': {
                  for (final MapEntry(key: id, value: names)
                      in search.chapters.entries)
                    '$id': [names.files, names.folders, names.segments],
                },
              },
        ]),
      );
    } on FileSystemException catch (error) {
      AppLogger.log('pending removals: $error', logLevel: LogLevel.warning);
    }
  }

  static Future<DownloadRemoval> begin(List<Chapter> chapters) async {
    final records = {
      for (final chapter in chapters)
        chapter.id!: ?downloadRepository.getById(chapter.id!),
    };
    final titles = _byTitle([
      for (final chapter in chapters)
        if (records.containsKey(chapter.id)) chapter,
    ]);
    final removed = [
      for (final title in titles)
        for (final chapter in title.chapters) (records[chapter.id]!, chapter),
    ];
    endDownloads([
      for (final (record, chapter) in removed)
        if (record.isDownload != true) chapter,
    ]);
    bool hasFiles(Chapter c) =>
        records[c.id]!.isDownload == true || records[c.id]!.namedById != null;
    final searches = await searchesFor([
      for (final (:manga, :chapters) in titles)
        if (chapters.where(hasFiles).toList() case final own
            when own.isNotEmpty)
          (manga: manga, chapters: own),
    ]);
    final removal = DownloadRemoval._(removed, searches);
    if (removed.isNotEmpty) {
      _waiting.add(removal);
      _keep();
    }
    await downloadRepository.deleteAll([for (final (r, _) in removed) r.id!]);
    return removal;
  }

  void _done() {
    if (_waiting.remove(this)) _keep();
  }

  int get count => _removed.length;

  Future<void> undo() async {
    if (_settled) return;
    _settled = true;
    await downloadRepository.restore(_removed);
    _done();
  }

  Future<void> commit() async {
    if (_settled) return;
    _settled = true;
    await _deleteInBackground([
      for (final search in _searches)
        (
          title: search.title,
          folders: search.folders,
          chapters: _stillGone(search),
        ),
    ]);
    await DownloadQueueOrder.forget({
      for (final (record, _) in _removed)
        if (downloadRepository.getById(record.id!) == null) record.id!,
    });
    _done();
  }
}
