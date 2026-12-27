import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_merge.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/uninstall_source.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path/path.dart' as p;

class LibrarySourceGroup {
  LibrarySourceGroup(this.itemType, this.sourceId, this.titles);

  final ItemType itemType;
  final int? sourceId;
  final List<Manga> titles;

  String? get source => titles.first.source;
  String get lang => titles.first.lang ?? '';
}

List<LibrarySourceGroup> librarySourceGroups({bool favoritesOnly = false}) {
  final groups = <(ItemType, int?, String?, String?), LibrarySourceGroup>{};
  for (final manga
      in favoritesOnly
          ? mangaRepository.getFavorites()
          : mangaRepository.getAll()) {
    final id = manga.sourceId;
    final key = id == null
        ? (manga.itemType, null, manga.source, manga.lang)
        : (manga.itemType, id, null, null);
    (groups[key] ??= LibrarySourceGroup(
      manga.itemType,
      id,
      [],
    )).titles.add(manga);
  }
  return groups.values.toList()
    ..sort((a, b) => b.titles.length.compareTo(a.titles.length));
}

({int chapters, int history, int updates}) recordsOf(LibrarySourceGroup group) {
  final ids = [for (final manga in group.titles) manga.id!];
  return (
    chapters: chapterRepository.countByMangaIds(ids),
    history: historyRepository.countByMangaIds(ids),
    updates: updateRepository.countByMangaIds(ids),
  );
}

Future<void> deleteSourceTitles(
  LibrarySourceGroup group,
  ProviderContainer container, {
  Source? extension,
}) async {
  for (final manga in group.titles) {
    for (final chapter in chapterRepository.getAllByMangaId(manga.id)) {
      chapter.manga.value = manga;
      await chapter.deleteDownloadedFiles();
    }
  }
  await mangaRepository.wipeMangas(group.titles);
  if (extension != null) await uninstallSource(container, extension);
}

List<List<Manga>> titlesOfOneName(List<Manga> titles) {
  final marks = RegExp(r'[^\p{L}\p{N}]', unicode: true);
  final byName = titles.groupListsBy(
    (manga) => (manga.name ?? '').toLowerCase().replaceAll(marks, ''),
  )..remove('');
  return [
    for (final titles in byName.values)
      if (titles.length > 1) titles,
  ];
}

class MergeMangaPreview {
  MergeMangaPreview({
    required this.totalChapters,
    required this.duplicateChapters,
    required this.duplicateTracks,
  });

  final int totalChapters;
  final int duplicateChapters;
  final int duplicateTracks;

  int get keptChapters => totalChapters - duplicateChapters;
}

String? _chapterDedupKey(Chapter c) =>
    (c.url ?? '').isNotEmpty ? c.url!.getUrlWithoutDomain : null;

MergeMangaPreview previewMergeManga(Manga primary, List<Manga> others) {
  final seenUrlKeys = <String>{
    for (final c in chapterRepository.getAllByMangaId(primary.id))
      ?_chapterDedupKey(c),
  };
  var totalChapters = 0;
  var duplicateChapters = 0;
  for (final other in others) {
    for (final c in chapterRepository.getAllByMangaId(other.id)) {
      totalChapters++;
      final key = _chapterDedupKey(c);
      if (key == null) continue;
      if (!seenUrlKeys.add(key)) duplicateChapters++;
    }
  }

  final seenLinks = <(int?, int?)>{
    for (final t in trackRepository.getAllByMangaId(primary.id))
      (t.syncId, t.season),
  };
  var duplicateTracks = 0;
  for (final other in others) {
    for (final t in trackRepository.getAllByMangaId(other.id)) {
      if (t.syncId != null && !seenLinks.add((t.syncId, t.season))) {
        duplicateTracks++;
      }
    }
  }

  return MergeMangaPreview(
    totalChapters: totalChapters,
    duplicateChapters: duplicateChapters,
    duplicateTracks: duplicateTracks,
  );
}

Future<void> mergeMangaGroup(Manga primary, List<Manga> others) async {
  final urlKeys = <String>{
    for (final c in chapterRepository.getAllByMangaId(primary.id))
      ?_chapterDedupKey(c),
  };
  for (final other in others) {
    for (final chapter in chapterRepository.getAllByMangaId(other.id)) {
      final key = _chapterDedupKey(chapter);
      final duplicate = key != null && !urlKeys.add(key);
      if (downloadRepository.getById(chapter.id!) == null) continue;
      chapter.manga.value = other;
      if (await _shareDownloadFolder(chapter, other, primary)) continue;
      if (duplicate) {
        await chapter.deleteDownloadedFiles();
      } else {
        await _moveDownload(chapter, primary);
      }
    }
  }

  await mergeTitles(primary.id!, [for (final o in others) o.id!]);
}

Future<bool> _shareDownloadFolder(Chapter chapter, Manga a, Manga b) async {
  Future<String> folder(Manga manga) async {
    chapter.manga.value = manga;
    return (await StorageProvider().getMangaMainDirectory(chapter))!.path;
  }

  final other = await folder(b);
  return p.equals(await folder(a), other);
}

Future<void> _moveDownload(Chapter chapter, Manga title) async {
  final files = [
    for (final file in await chapter.downloadedFilesOnDisk())
      if (FileSystemEntity.typeSync(file.path) != FileSystemEntityType.notFound)
        file,
  ];
  if (files.isEmpty) return;
  final record = downloadRepository.getById(chapter.id!)!;
  final old = downloadNames(chapter);
  chapter.manga.value = title;
  final folder = (await downloadDirectories(chapter)).first.path;
  // Stay in the same download location, rename can't cross drives
  String destination(FileSystemEntity file, String name) => p.join(
    p.dirname(p.dirname(p.dirname(file.path))),
    p.basename(p.dirname(folder)),
    p.basename(folder),
    name,
  );
  var names = old;
  if (record.namedById != true &&
      (namesakeHoldsPlainName(chapter) ||
          files.any(
            (f) =>
                FileSystemEntity.typeSync(destination(f, p.basename(f.path))) !=
                FileSystemEntityType.notFound,
          ))) {
    names = downloadNames(chapter, namedById: true);
    await downloadRepository.save(record..namedById = true);
  }
  final renamed = {
    for (var i = 0; i < names.files.length; i++) old.files[i]: names.files[i],
    for (var i = 0; i < names.folders.length; i++)
      old.folders[i]: names.folders[i],
  };
  for (final file in files) {
    final name = p.basename(file.path);
    final target = destination(file, renamed[name] ?? name);
    try {
      Directory(p.dirname(target)).createSync(recursive: true);
      file.renameSync(target);
    } on FileSystemException catch (error) {
      AppLogger.log(
        'merge: ${file.path} stays: $error',
        logLevel: LogLevel.warning,
      );
    }
  }
}
