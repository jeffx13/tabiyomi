import 'dart:io';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/local_books/local_directory_access.dart';
import 'package:mangayomi/services/local_books/local_folder_edits.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/local_identity.dart';
import 'package:mangayomi/services/local_books/scan_rules.dart';
import 'package:mangayomi/utils/log/logger.dart';

typedef FoundFile = ({
  String path,
  bool imageFolder,
  String virtualPath,
  String stamp,
  int? modified,
});

Future<FoundFile?> foundFile(
  FileSystemEntity entity,
  String virtualPath,
  bool imageFolder,
) async {
  try {
    final stat = await entity.stat();
    final exists = stat.type != FileSystemEntityType.notFound;
    final listed = listedFile(
      exists: exists,
      offDevice: LocalDirectoryAccess.notDownloaded.contains(entity.path),
      size: stat.size,
      modified: exists ? stat.modified.millisecondsSinceEpoch : null,
    );
    if (listed == null) return null;
    return (
      path: entity.path,
      imageFolder: imageFolder,
      virtualPath: virtualPath,
      stamp: listed.stamp,
      modified: listed.modified,
    );
  } catch (_) {
    return null;
  }
}

class TitlePlan {
  TitlePlan(this.manga, this.path);

  Manga manga;

  final String path;

  bool changed = false;
  final found = <FoundFile>[];

  final moved = <Chapter>[];
}

Map<String, List<Chapter>> chaptersByFile(
  Iterable<Chapter> chapters,
  List<LocalFolder> localFolders,
) {
  final byPath = <String, List<Chapter>>{};
  for (final c in chapters) {
    if ((c.archivePath ?? '').isEmpty) continue;
    final path = localVirtualPathFromStoredPath(c.archivePath, localFolders);
    byPath.putIfAbsent(path, () => []).add(c);
  }
  return byPath;
}

class SavedTitles {
  SavedTitles._(
    this.mangas,
    this.chaptersByManga,
    this.chapterStamps,
    this.shadowed,
  ) : _before = {
        for (final m in mangas.values)
          m.id!: Manga(
            name: m.name,
            author: m.author,
            artist: m.artist,
            description: m.description,
            genre: m.genre,
            status: m.status,
            customCoverImage: m.customCoverImage,
            coverStamp: m.coverStamp,
            link: m.link,
            lastUpdate: m.lastUpdate,
            source: m.source,
            lang: m.lang,
            imageUrl: m.imageUrl,
            sourceId: m.sourceId,
          ),
      };

  final Map<String, Manga> mangas;
  final Map<int, Manga> _before;
  final Map<int, List<Chapter>> chaptersByManga;

  final Map<String, String?> chapterStamps;

  final Set<int> shadowed;

  Manga? before(Manga manga) => _before[manga.id];

  List<Chapter> chaptersOf(Manga manga) =>
      chaptersByManga[manga.id] ?? const <Chapter>[];

  static Future<SavedTitles> load(List<LocalFolder> localFolders) async {
    final mangas = await mangaRepository.getAllLocal();
    final chapters = await chapterRepository.getAllByMangaIds(
      mangas.map((m) => m.id),
    );
    final chaptersByManga = <int, List<Chapter>>{};
    for (final chap in chapters) {
      chaptersByManga.putIfAbsent(chap.mangaId!, () => []).add(chap);
    }
    final rows = [
      for (final m in mangas)
        (
          id: m.id!,
          link: localVirtualPathFromStoredPath(m.link!, localFolders),
          favorite: m.favorite == true,
          used: titleHasProgress(m, chaptersByManga[m.id] ?? const <Chapter>[]),
        ),
    ];
    final (:keep, :drop, :shadowed) = oneRowPerTitle(rows);
    final byId = {for (final m in mangas) m.id!: m};
    if (drop.isNotEmpty) {
      AppLogger.log('[local] dropping ${drop.length} second rows of a title');
      await mangaRepository.wipeMangas([for (final id in drop) byId[id]!]);
    }
    return SavedTitles._(
      {
        for (final MapEntry(key: link, value: id) in keep.entries)
          link: byId[id]!,
      },
      chaptersByManga,
      {
        for (final c in chapters)
          localVirtualPathFromStoredPath(c.archivePath, localFolders):
              c.fileStamp,
      },
      shadowed,
    );
  }
}
