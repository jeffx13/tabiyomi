import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/archive_reader/models/models.dart';
import 'package:mangayomi/services/archive_reader/providers/archive_reader_providers.dart';
import 'package:mangayomi/services/default_category.dart';
import 'package:mangayomi/services/local_books/audio_title.dart';
import 'package:mangayomi/services/local_books/epub_package.dart';
import 'package:mangayomi/services/local_books/epub_structure.dart';
import 'package:mangayomi/services/local_books/file_scanner.dart';
import 'package:mangayomi/services/local_books/import_rules.dart';
import 'package:mangayomi/services/local_books/local_directory_access.dart';
import 'package:mangayomi/services/local_books/local_directory_resolver.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/local_identity.dart';
import 'package:mangayomi/services/local_books/local_sync.dart'
    show isLocalTitle;
import 'package:mangayomi/services/local_books/place_file.dart';
import 'package:mangayomi/services/local_books/scan_report.dart';
import 'package:mangayomi/services/local_books/scan_rules.dart' show isStoredId;
import 'package:mangayomi/services/local_books/scan_writes.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/manga_cover_actions.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shiori/shiori.dart';

part 'local_archive.g.dart';

const backupExtensions = ['backup', 'tachibk', 'gz'];

Future<List<PlatformFile>> pickImportFiles(
  ItemType itemType, {
  bool backups = false,
}) => FilePicker.pickFiles(
  type: FileType.custom,
  allowedExtensions: [
    // Android has no MIME type for these, bin makes them pickable
    if (backups) ...[...backupExtensions, if (isAndroid) 'bin'],
    ...switch (itemType) {
      ItemType.manga => archiveExtensions,
      ItemType.anime => [...videoExtensions, ...audioExtensions],
      ItemType.novel => bookExtensions,
    },
  ],
  linuxOptions: const LinuxOptions(lockParentWindow: true),
);

@riverpod
Future<ImportResult> importArchivesFromFile(
  Ref ref,
  Manga? mManga, {
  required ItemType itemType,
  bool splitChapters = true,
  List<PlatformFile>? picked,
}) async {
  final keepAlile = ref.keepAlive();
  try {
    var result = const ImportResult();
    final files = picked ?? await pickImportFiles(itemType);
    final paths = [for (final file in files) ?file.path];
    final folder = mManga == null ? null : await folderOfTitle(mManga);
    if (files.isNotEmpty && folder != null) {
      result = await _importInto(
        ref,
        paths,
        dir: folder,
        at: mManga!.link!,
        asOne: true,
      );
    } else if (files.isNotEmpty &&
        mManga == null &&
        (itemType != ItemType.anime || paths.every(isAudioFile))) {
      result = await importIntoBooksFolder(
        ref,
        paths,
        series: await askVolumes(paths),
      );
    } else if (files.isNotEmpty) {
      final dateNow = DateTime.now().millisecondsSinceEpoch;
      final manga =
          mManga ??
          Manga(
            source: 'archive',
            author: '',
            itemType: itemType,
            genre: [],
            imageUrl: '',
            lang: '',
            link: '',
            name: nameWithoutEnding(files.first.path!),
            dateAdded: dateNow,
            lastUpdate: dateNow,
            status: Status.unknown,
            description: '',
            isLocalArchive: true,
            artist: '',
            updatedAt: dateNow,
            sourceId: null,
          );
      if (mManga == null) putInLibrary(manga);

      await fillTitle(manga, (keep) async {
        for (var file in files.reversed) {
          final path = await keep(file.path!);
          final mangaId = manga.id!;
          (String, LocalExtensionType, Uint8List, String)? data =
              itemType == ItemType.manga
              ? await ref.watch(getArchivesDataFromFileProvider(path).future)
              : null;
          String name = nameWithoutEnding(path);

          final book = itemType == ItemType.novel && hasSections(path)
              ? await readEpubStructureInIsolate(path)
              : null;
          if (await book?.cover?.fitCover() case final cover?) {
            manga.customCoverImage = cover;
          }
          await mangaRepository.writeTransactionAsync(() async {
            await mangaRepository.putAsync(manga);
            final List<Chapter> chapters = [];
            if (book != null) {
              final rows = splitChapters
                  ? book.chapterRows
                  : const <EpubChapterRow>[];
              for (final (i, row) in rows.indexed) {
                chapters.add(
                  Chapter(
                      mangaId: mangaId,
                      name: row.name,
                      archivePath: path,
                      url: row.id,
                      number: i + 1,
                      updatedAt: DateTime.now().millisecondsSinceEpoch,
                    )
                    ..depth = row.depth
                    ..manga.value = manga,
                );
              }
              if (rows.isEmpty) {
                chapters.add(
                  Chapter(
                    mangaId: mangaId,
                    name: book.title.isEmpty ? name : book.title,
                    archivePath: path,
                    updatedAt: DateTime.now().millisecondsSinceEpoch,
                  )..manga.value = manga,
                );
              }
            } else {
              chapters.add(
                Chapter(
                  name: itemType == ItemType.manga ? data!.$1 : name,
                  archivePath: itemType == ItemType.manga ? data!.$4 : path,
                  mangaId: manga.id,
                  updatedAt: DateTime.now().millisecondsSinceEpoch,
                )..manga.value = manga,
              );
            }
            for (final chapter in chapters) {
              await chapterRepository.putAsync(chapter);
              await chapter.manga.save();
            }
          });
        }
      });
      if (itemType == ItemType.novel) {
        await numberBookFilesAsOne(manga, await getAllLocalFolders());
      }
      if (mManga == null) result = ImportResult(titles: [manga]);
    }
    keepAlile.close();
    return result;
  } catch (e) {
    keepAlile.close();
    rethrow;
  }
}

/// The OS empties the picker's folder, so [import] keeps a copy
Future<void> fillTitle(
  Manga title,
  Future<void> Function(Future<String> Function(String source) keep) import,
) async {
  final isNew = !isStoredId(title.id);
  final made = <String>[];
  try {
    await import((source) async {
      if (!isStoredId(title.id)) await mangaRepository.save(title);
      if (!await _isTemporary(source)) return source;
      final folder = await _importFolder(title.id!);
      if (folder == null) return source;
      await folder.create(recursive: true);
      final kept = await _place(source, folder.path);
      if (!kept.existed) made.add(kept.path);
      return kept.path;
    });
  } catch (_) {
    final filled = {
      if (isStoredId(title.id))
        for (final chapter in chapterRepository.getAllByMangaId(title.id))
          chapter.archivePath,
    };
    if (isNew && isStoredId(title.id) && filled.isEmpty) {
      await mangaRepository.delete(title.id!);
    }
    for (final path in made) {
      if (!filled.contains(path)) await _discard([path], p.dirname(path), true);
    }
    rethrow;
  }
}

@riverpod
Future<ImportResult> openedFiles(
  Ref ref,
  List<String> paths, {
  String? series,
}) async {
  final keepAlive = ref.keepAlive();
  try {
    return await importIntoBooksFolder(ref, paths, series: series);
  } finally {
    keepAlive.close();
    for (final path in paths) {
      await discardHandover(path);
    }
  }
}

Future<void> discardHandover(String path) async {
  final handover = p.dirname(path);
  if (p.basename(p.dirname(handover)) != 'Opened') return;
  try {
    await Directory(handover).delete(recursive: true);
  } catch (_) {}
}

class ImportResult {
  const ImportResult({
    this.titles = const [],
    this.alreadyThere = const [],
    this.unreadable = const [],
    this.unreachable,
  });

  final List<Manga> titles;

  final List<String> alreadyThere;

  final List<String> unreadable;

  final String? unreachable;

  String? get message {
    final lines = [
      if (unreachable case final folder?)
        localizedMessage((l) => l.book_not_added(folder)),
      if (unreadable.isNotEmpty)
        localizedMessage(
          (l) => l.local_books_unreadable(unreadable.join(', ')),
        ),
      if (alreadyThere.isNotEmpty)
        localizedMessage((l) => l.book_already_there(alreadyThere.join(', '))),
    ];
    return lines.isEmpty ? null : lines.join('\n');
  }

  bool get failed => unreachable != null || unreadable.isNotEmpty;
}

void reportImport(ImportResult result) {
  final message = result.message;
  if (message == null) return;
  botToast(
    message,
    tone: result.failed ? ShioriToastTone.error : ShioriToastTone.info,
    second: 6,
    maxLines: 3,
  );
}

Future<String?> askVolumes(List<String> paths, {BuildContext? context}) async {
  var series = seriesOf([for (final path in paths) p.basename(path)]);
  if (series == null && paths.length > 1 && paths.every(isAudioFile)) {
    series = await sharedAlbum(paths);
  }
  context ??= navigatorKey.currentContext;
  if (series == null || context == null || !context.mounted) return null;
  final l10n = l10nLocalizations(context)!;
  final one = await showShioriConfirm(
    context,
    title: l10n.import_volumes_title,
    message: l10n.import_volumes_msg(paths.length, series),
    confirmLabel: l10n.import_volumes_one,
    cancelLabel: l10n.import_volumes_separate,
  );
  return one ? series : null;
}

Future<ImportResult> importIntoBooksFolder(
  Ref ref,
  List<String> paths, {
  String? series,
}) async {
  if (paths.isEmpty) return const ImportResult();
  paths = [
    for (final path in paths)
      await FileSystemEntity.isDirectory(path)
          ? await packEpubFolder(path)
          : path,
  ];
  final folder = await getBooksFolder();
  final folderPath = folder?.path;
  if (folder == null || folderPath == null) {
    return ImportResult(unreachable: folder?.name ?? '');
  }
  final resolved = await resolveLocalDirectoryPath(
    folderPath,
    logContext: 'importIntoBooksFolder',
    ask: true,
  );
  final own = await getLocalLibrary();
  if (!resolved.exists && !(own != null && p.equals(own.path, folderPath))) {
    return ImportResult(unreachable: folder.name);
  }
  final home = LocalFolder(name: folder.name, path: resolved.path);
  final dir = series == null
      ? resolved.path
      : await _folderFor(series, home, typeOfFile(paths.first));
  return _importInto(
    ref,
    paths,
    dir: dir,
    at: getLocalVirtualPath(home, dir),
    asOne: series != null,
  );
}

Future<String?> folderOfTitle(Manga title) async {
  if (!isLocalTitle(title)) return null;
  final path = await resolveLocalArchivePath(title.link ?? '');
  return await Directory(path).exists() ? path : null;
}

Future<String> _folderFor(
  String series,
  LocalFolder home,
  ItemType type,
) async {
  final folders = await getAllLocalFolders();
  final others = {
    for (final title in await mangaRepository.getAllLocal())
      if (title.itemType != type)
        localVirtualPathFromStoredPath(title.link, folders),
  };
  final name = fileSafeName(series);
  String at(int n) => p.join(home.path!, n == 1 ? name : '$name $n');
  var n = 1;
  while (others.contains(getLocalVirtualPath(home, at(n)))) {
    n++;
  }
  return at(n);
}

Future<ImportResult> _importInto(
  Ref ref,
  List<String> paths, {
  required String dir,
  required String at,
  required bool asOne,
}) async {
  final madeDir = !await Directory(dir).exists();
  await Directory(dir).create(recursive: true);
  final placed = <({String path, bool existed})>[];
  final saved = <int>[];
  final savedNames = <String>[];
  final failed = <String>[];
  final savedFiles = asOne ? null : await _savedFiles();
  try {
    for (final path in paths) {
      if (isArchiveFile(path) && !await _hasPages(ref, path)) {
        failed.add(p.basename(path));
        if (await _isTemporary(path)) await _discard([path], dir, false);
        continue;
      }
      final id = savedFiles == null
          ? null
          : await _savedTitleOf(path, savedFiles);
      if (id != null) {
        saved.add(id);
        savedNames.add(p.basename(path));
        if (await _isTemporary(path)) await _discard([path], dir, false);
        continue;
      }
      placed.add(await _place(path, dir));
    }
  } catch (_) {
    await _discard(
      [
        for (final f in placed)
          if (!f.existed) f.path,
      ],
      dir,
      madeDir,
    );
    rethrow;
  }
  if (placed.isNotEmpty) await scanLocalFolders(ref);
  final unreadable = {
    for (final file in ref.read(localScanReportStateProvider).unreadable)
      if (file.reason == UnreadableReason.cantRead) file.path,
  };
  final folders = await getAllLocalFolders();
  final locals = await mangaRepository.getAllLocal();
  final titles = [
    for (final m in locals)
      if (saved.contains(m.id)) m,
  ];
  final discard = <String>[];
  for (final file in placed) {
    final own = p.posix.join(at, p.basename(file.path));
    final link = asOne ? at : own;
    final manga = locals
        .where((m) => localVirtualPathFromStoredPath(m.link, folders) == link)
        .firstOrNull;
    if (unreadable.contains(own) || manga == null) {
      failed.add(p.basename(file.path));
      if (!file.existed) discard.add(file.path);
    } else if (!titles.any((t) => t.id == manga.id)) {
      titles.add(manga);
    }
  }
  await _discard(discard, dir, madeDir);
  for (final manga in titles) {
    if (manga.favorite != true) {
      putInLibrary(manga);
      await mangaRepository.save(manga);
    }
  }
  return ImportResult(
    titles: titles,
    alreadyThere: [
      ...savedNames,
      for (final file in placed)
        if (file.existed && !failed.contains(p.basename(file.path)))
          p.basename(file.path),
    ],
    unreadable: failed,
  );
}

Future<bool> _hasPages(Ref ref, String path) async {
  try {
    await ref.read(getArchivesDataFromFileProvider(path).future);
    return true;
  } catch (e) {
    AppLogger.log('[local] cannot read $path: $e');
    return false;
  }
}

Future<Map<String, Map<String, int>>> _savedFiles() async {
  final locals = await mangaRepository.getAllLocal();
  final byName = <String, Map<String, int>>{};
  for (final c in await chapterRepository.getAllByMangaIds(
    locals.map((m) => m.id),
  )) {
    final file = c.archivePath ?? '';
    if (file.isEmpty || c.mangaId == null) continue;
    byName.putIfAbsent(p.basename(file), () => {})[file] = c.mangaId!;
  }
  return byName;
}

Future<int?> _savedTitleOf(
  String source,
  Map<String, Map<String, int>> savedFiles,
) async {
  final files = savedFiles[p.basename(source)] ?? const {};
  for (final MapEntry(key: file, value: id) in files.entries) {
    final path = await resolveLocalArchivePath(file);
    final offDevice = LocalDirectoryAccess.notDownloaded.contains(path)
        ? await LocalDirectoryAccess.fileSize(path) ?? -1
        : null;
    if (await sameFile(source, path, offDeviceSize: offDevice)) return id;
  }
  return null;
}

Future<void> _discard(List<String> files, String dir, bool madeDir) async {
  for (final file in files) {
    try {
      await File(file).delete();
    } catch (_) {}
  }
  try {
    if (madeDir && Directory(dir).listSync().isEmpty) {
      await Directory(dir).delete();
    }
  } catch (_) {}
}

const _imports = 'imports';

/// Isar reuses ids, a folder's number doesn't say whose files it has
Future<Directory?> _importFolder(int titleId) async {
  final storage = await StorageProvider().getDefaultDirectory();
  if (storage == null) return null;
  final root = p.join(storage.path, _imports);
  for (final chapter in chapterRepository.getAllByMangaId(titleId)) {
    final path = await resolveLocalArchivePath(chapter.archivePath ?? '');
    if (isWithinAny(path, [root])) return Directory(p.dirname(path));
  }
  var number = titleId;
  while (Directory(p.join(root, '$number')).existsSync()) {
    number++;
  }
  return Directory(p.join(root, '$number'));
}

/// Import folders of the titles, or single files if another title shares one
Future<Set<String>> keptCopies(List<Manga> titles) async {
  final ids = {
    for (final title in titles)
      if (title.isLocalArchive ?? false) title.id,
  };
  if (ids.isEmpty) return const {};
  final storage = await StorageProvider().getDefaultDirectory();
  if (storage == null) return const {};
  final own = <String>{}, others = <String>{};
  for (final chapter in chapterRepository.getAllWithFileIn(_imports)) {
    final path = await resolveLocalArchivePath(chapter.archivePath!);
    if (!isWithinAny(path, [p.join(storage.path, _imports)])) continue;
    (ids.contains(chapter.mangaId) ? own : others).add(
      p.normalize(withoutPrivate(path)),
    );
  }
  final shared = others.map(p.dirname).toSet();
  return {
    for (final file in own.difference(others))
      if (shared.contains(p.dirname(file))) file else p.dirname(file),
  }..removeWhere(
    (path) => FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound,
  );
}

/// Windows can't delete a file that is open
bool deleteKeptCopies(Set<String> copies) {
  var all = true;
  for (final path in copies) {
    try {
      FileSystemEntity.isDirectorySync(path)
          ? Directory(path).deleteSync(recursive: true)
          : File(path).deleteSync();
    } on FileSystemException {
      all = false;
    }
  }
  return all;
}

Future<bool> _isTemporary(String path) async {
  final documents = (await getApplicationDocumentsDirectory()).path;
  return isWithinAny(path, [
    (await getTemporaryDirectory()).path,
    // iOS pickers use tmp, but getTemporaryDirectory() is Library/Caches
    if (Platform.isIOS) Directory.systemTemp.path,
    p.join(documents, 'Inbox'),
  ]);
}

Future<({String path, bool existed})> _place(String source, String dir) async =>
    placeFile(
      source,
      dir,
      temporary: await _isTemporary(source),
      notDownloaded: LocalDirectoryAccess.notDownloaded,
    );
