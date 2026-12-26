library;

import 'dart:io';

import 'package:collection/collection.dart' show compareNatural;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:path/path.dart' as p;

bool isHiddenSystemFile(String path) {
  final name = path.replaceAll('\\', '/').split('/').last;
  return name.startsWith('.');
}

bool isDetailsFile(String path) =>
    p.basename(path).toLowerCase() == 'details.json';

bool _endsIn(List<String> extensions, String path) =>
    !isHiddenSystemFile(path) &&
    extensions.contains(p.extension(path).toLowerCase().replaceFirst('.', ''));

bool isLocalImageFile(String path) =>
    !isHiddenSystemFile(path) && isRecognizedImageFile(path);

const _archiveExtensions = ['cbz', 'zip', 'cbt', 'tar', 'cbr', 'rar'];

bool isArchiveFile(String path) => _endsIn(_archiveExtensions, path);

const videoExtensions = [
  'mp4',
  'mkv',
  'webm',
  'm4v',
  'mov',
  'avi',
  'flv',
  'wmv',
  'mpeg',
  'mpg',
  'ts',
  'mts',
  'm2ts',
  'vob',
  'ogv',
  '3gp',
];

bool isVideoFile(String path) => _endsIn(videoExtensions, path);

bool isEpubFile(String path) => _endsIn(const ['epub'], path);

bool isTxtFile(String path) => _endsIn(const ['txt'], path);

bool hasSections(String path) => isEpubFile(path) || isTxtFile(path);

const audioExtensions = ['m4b', 'm4a', 'mp3', 'aac', 'ogg', 'opus', 'flac'];

bool isAudioFile(String path) => _endsIn(audioExtensions, path);

const bookExtensions = ['epub', 'mobi', 'azw3', 'azw', 'fb2', 'fbz', 'txt'];

bool isBookFile(String path) => _endsIn(bookExtensions, path);

final _endings = RegExp(
  '(\\.(${[..._archiveExtensions, ...videoExtensions, ...audioExtensions, ...bookExtensions, 'torrent'].join('|')}))+\$',
  caseSensitive: false,
);

String nameWithoutEnding(String path) =>
    path.split(RegExp(r'[/\\]')).last.replaceFirst(_endings, '');

ItemType typeOfFile(String path) => isBookFile(path)
    ? ItemType.novel
    : isVideoFile(path) || isAudioFile(path)
    ? ItemType.anime
    : ItemType.manga;

final _chinesePlace = RegExp('第([〇零一二三四五六七八九十百千两兩]+)');

int compareFileNames(String a, String b) =>
    compareNatural(_counted(a), _counted(b));

String _counted(String name) {
  final lower = name.toLowerCase();
  return lower.contains('第')
      ? lower.replaceAllMapped(
          _chinesePlace,
          (m) => '第${ChapterRecognition.chineseNumber(m[1]!)}',
        )
      : lower;
}

ItemType? localTitleType({
  required bool hasImageFolders,
  required bool hasArchives,
  required bool hasVideos,
  required bool hasBooks,
  bool hasAudio = false,
}) {
  if (hasImageFolders || (hasArchives && !hasVideos)) return ItemType.manga;
  if (hasVideos) return ItemType.anime;
  if (hasBooks) return ItemType.novel;
  if (hasAudio) return ItemType.anime;
  return null;
}

({bool imageFolders, bool archives, bool videos, bool books, bool audio})
titleContent(
  ItemType type, {
  required bool imageFolders,
  required bool archives,
  required bool videos,
  required bool books,
  bool audio = false,
}) => (
  imageFolders: imageFolders && type == ItemType.manga,
  archives: archives && type == ItemType.manga,
  videos: videos && type == ItemType.anime,
  books: books && type == ItemType.novel,
  audio: audio && !videos && type == ItemType.anime,
);

File? findCoverFile(List<File> imageFiles, {required bool allowUnnamed}) {
  if (imageFiles.isEmpty) return null;
  final sorted = [...imageFiles]..sort((a, b) => a.path.compareTo(b.path));
  final namedCover = sorted.where((file) {
    final name = p.basenameWithoutExtension(file.path).toLowerCase();
    return name == 'cover' ||
        name == 'folder' ||
        name == 'poster' ||
        name == 'thumbnail' ||
        name.contains('cover');
  }).firstOrNull;
  return namedCover ??
      (allowUnnamed && sorted.length == 1 ? sorted.first : null);
}
