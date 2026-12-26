import 'dart:io';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/web_chapter_files.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/reg_exp_matcher.dart';
import 'package:path/path.dart' as p;

class DownloadedChapter {
  final File? archive;

  final Directory? pagesDirectory;

  final List<File> pageFiles;

  int get pageCount => pageFiles.length;

  const DownloadedChapter.fromArchive(File this.archive)
    : pagesDirectory = null,
      pageFiles = const [];

  const DownloadedChapter.fromPages(
    Directory this.pagesDirectory, {
    required this.pageFiles,
  }) : archive = null;
}

String downloadName(Chapter chapter, {bool? namedById}) {
  final plain = _plainName(chapter);
  return namedById ?? downloadNamedById(chapter)
      ? '$plain [${chapter.id}]'
      : plain;
}

bool downloadNamedById(Chapter chapter, {Iterable<Chapter>? inFolder}) {
  if (chapter.id == null) return false;
  final record = downloadRepository.getById(chapter.id!);
  return record?.namedById ??
      (record?.isDownload != true && namesakeHoldsPlainName(chapter, inFolder));
}

String _plainName(Chapter chapter) =>
    (chapter.name ?? '').replaceForbiddenCharacters(' ');

String chapterFolderName(Chapter chapter, {bool? namedById}) {
  final scanlator = chapter.scanlator?.isNotEmpty ?? false
      ? "${chapter.scanlator!.replaceForbiddenCharacters('_')}_"
      : "";
  final folder =
      (scanlator + (chapter.name ?? '').replaceForbiddenCharacters('_').trim())
          .limitUtf8Bytes(maxFileNameStemBytes);
  if (_noFolderOfItsOwn(folder)) return 'chapter_${chapter.id}';
  return namedById ?? downloadNamedById(chapter)
      ? '$folder [${chapter.id}]'
      : folder;
}

// Only dots or spaces means this folder or its parent on Windows
bool _noFolderOfItsOwn(String name) => RegExp(r'^[ .]*$').hasMatch(name);

String titleFolderName(Manga manga) {
  final folder = manga.name!.replaceForbiddenCharacters('_');
  return _noFolderOfItsOwn(folder) ? 'title_${manga.id}' : folder;
}

String segmentFolderPrefix(int? chapterId) => '.tmp_hls_${chapterId}_';

typedef DownloadNames = ({
  List<String> files,
  List<String> folders,
  String segments,
});

DownloadNames downloadNames(
  Chapter chapter, {
  bool? namedById,
  Iterable<Chapter>? inFolder,
}) {
  final byId = namedById ?? downloadNamedById(chapter, inFolder: inFolder);
  final name = downloadName(chapter, namedById: byId);
  return (
    files: [
      '$name.cbz',
      '$name.mp4',
      '$name.mp4.part',
      '$name.mp4.part.meta',
      '$name.danmaku.json',
    ],
    folders: [
      '${name}_subtitles',
      downloadedSoundFolder(name),
      chapterFolderName(chapter, namedById: byId),
    ],
    segments: segmentFolderPrefix(chapter.id),
  );
}

List<Chapter> chaptersInFolderOf(Manga manga) => [
  for (final title in [manga, ...mangaRepository.getNamesakes(manga)])
    ...chapterRepository.getAllByMangaId(title.id),
];

bool namesakeHoldsPlainName(Chapter chapter, [Iterable<Chapter>? inFolder]) {
  final name = _plainName(chapter);
  return (inFolder ?? chaptersInFolderOf(chapter.manga.value!)).any((c) {
    if (c.id == chapter.id || _plainName(c) != name) return false;
    final record = downloadRepository.getById(c.id!);
    return record != null && record.namedById != true;
  });
}

String downloadedSoundFolder(String name) => '$name$soundFolderSuffix';

const soundFolderSuffix = '_audiotrack';

Future<Directory> downloadedSubtitlesDirectory(Chapter episode) async {
  final directories = await downloadDirectories(episode);
  final name = downloadName(episode);
  final directory = directories.firstWhere(
    (d) => File(p.join(d.path, '$name.mp4')).existsSync(),
    orElse: () => directories.first,
  );
  return Directory(p.join(directory.path, '${name}_subtitles'));
}

List<String> earlierLocationsAfterMove(
  List<String> earlier, {
  required String from,
  required String to,
}) => [
  for (final location in {...earlier, from})
    if (location != to) location,
];

Future<List<Directory>> downloadDirectories(
  Chapter chapter, {
  Settings? settings,
}) async {
  final storage = StorageProvider();
  final directories = <Directory>[
    ?await storage.getMangaMainDirectory(chapter, settings: settings),
  ];
  for (final earlier in await storage.getEarlierDownloadSettings(
    settings: settings,
  )) {
    final directory = await storage.getMangaMainDirectory(
      chapter,
      settings: earlier,
    );
    if (directory != null && directory.existsSync()) directories.add(directory);
  }
  return directories;
}

Future<Directory?> downloadedTextDirectory(Chapter chapter) async {
  for (final mangaDirectory in await downloadDirectories(chapter)) {
    final directory = await StorageProvider().getMangaChapterDirectory(
      chapter,
      mangaMainDirectory: mangaDirectory,
    );
    if (directory != null && downloadedChapterFile(directory) != null) {
      return directory;
    }
  }
  return null;
}

Future<DownloadedChapter?> findDownloadedChapter(Chapter chapter) async {
  final chapterId = chapter.id;
  if (chapterId == null || chapter.name == null) return null;

  // A page folder may be partial, only the record says it's done
  final isComplete = downloadRepository.getById(chapterId)?.isDownload ?? false;
  final namedById = downloadNamedById(chapter);
  final chapterDirectory = await StorageProvider().getMangaChapterDirectory(
    chapter,
    namedById: namedById,
  );
  if (chapterDirectory == null) return null;

  return findDownloadedChapterIn(
    await downloadDirectories(chapter),
    chapterName: downloadName(chapter, namedById: namedById),
    chapterDirectoryName: p.basename(chapterDirectory.path),
    isComplete: isComplete,
  );
}

Future<DownloadedChapter?> findDownloadedChapterIn(
  Iterable<Directory> mangaDirectories, {
  required String chapterName,
  required String chapterDirectoryName,
  required bool isComplete,
}) async {
  for (final mangaDirectory in mangaDirectories) {
    final archive = File(p.join(mangaDirectory.path, '$chapterName.cbz'));
    if (await archive.exists()) return DownloadedChapter.fromArchive(archive);

    if (!isComplete) continue;
    final pagesDirectory = Directory(
      p.join(mangaDirectory.path, chapterDirectoryName),
    );
    final pageFiles = await listDownloadedPageFiles(pagesDirectory);
    if (pageFiles.isNotEmpty) {
      return DownloadedChapter.fromPages(pagesDirectory, pageFiles: pageFiles);
    }
  }
  return null;
}

/// List once, checking each page froze the app
Future<List<File>> listDownloadedPageFiles(Directory directory) async {
  if (!await directory.exists()) return const [];
  final names = <String>{
    await for (final entity in directory.list())
      if (entity is File) p.basename(entity.path),
  };
  final pages = <File>[];
  for (var index = 0; ; index++) {
    final base = padIndex(index);
    final extension = knownPageImageExtensions
        .where((extension) => names.contains('$base$extension'))
        .firstOrNull;
    if (extension == null) {
      final laterPage = RegExp(r'^(\d+)(\.\w+)$');
      final hasLaterPage = names.any((name) {
        final match = laterPage.firstMatch(name);
        return match != null &&
            knownPageImageExtensions.contains(match[2]) &&
            (int.tryParse(match[1]!) ?? 0) > index + 1;
      });
      return hasLaterPage ? const [] : pages;
    }
    pages.add(File(p.join(directory.path, '$base$extension')));
  }
}
