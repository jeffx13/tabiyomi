library;

import 'dart:io';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/local_books/local_directory_access.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/local_identity.dart';
import 'package:mangayomi/services/local_books/open_messages.dart';
import 'package:mangayomi/services/local_books/opened_files.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:path/path.dart' as p;

const _remembered = 50;

bool isOpenedVideo(Manga? manga) => manga?.source == openedVideoSource;

typedef VideoFile = ({String name, String path, int size});

String _identity(VideoFile file) => '${file.name}/${file.size}';

String videoSeriesName(String fileName) {
  final base = p.basenameWithoutExtension(fileName);
  final name = base
      .replaceAll(RegExp(r'\[[^\]]*\]|【[^】]*】|\([^)]*\)'), ' ')
      .replaceFirst(
        RegExp(
          r'(\s*-\s*\d+(v\d)?|[\s._]+(S\d+\s*)?E[Pp]?\d+|\s*第\s*\d+\s*[集话話])\s*$',
        ),
        '',
      )
      .replaceAll(RegExp(r'[._]|\s+'), ' ')
      .trim();
  return name.isEmpty ? base : name;
}

Future<Chapter> keepOpenedVideos(List<VideoFile> files) async {
  final before = [
    for (final manga in mangaRepository.getLocalArchive())
      if (isOpenedVideo(manga)) manga,
  ]..sort((a, b) => (b.dateAdded ?? 0).compareTo(a.dateAdded ?? 0));
  final places = [
    for (final manga in before) ...chapterRepository.getAllByMangaId(manga.id),
  ]..sort((a, b) => (a.updatedAt ?? 0).compareTo(b.updatedAt ?? 0));
  final placeOf = {for (final chapter in places) chapter.url: chapter};

  final now = DateTime.now().millisecondsSinceEpoch;
  final manga = Manga(
    source: openedVideoSource,
    author: '',
    artist: '',
    itemType: ItemType.anime,
    genre: [],
    imageUrl: '',
    lang: '',
    link: '',
    name: videoSeriesName(files.first.name),
    dateAdded: now,
    lastUpdate: now,
    updatedAt: now,
    status: Status.unknown,
    description: '',
    isLocalArchive: true,
    sourceId: null,
  );
  late Chapter first;
  await mangaRepository.writeTransaction(() {
    mangaRepository.putSync(manga);
    for (final file in files.reversed) {
      final left = placeOf[_identity(file)];
      first = Chapter(
        mangaId: manga.id,
        name: p.basenameWithoutExtension(file.name),
        url: _identity(file),
        archivePath: file.path,
        lastPageRead: left?.lastPageRead,
        duration: left?.duration,
        updatedAt: now,
      )..manga.value = manga;
      chapterRepository.putSync(first);
      first.manga.saveSync();
    }
  });

  final opened = {for (final file in files) _identity(file)};
  var held = files.length;
  final gone = [
    for (final old in before)
      if (chapterRepository.getAllByMangaId(old.id) case final chapters
          when chapters.every((c) => opened.contains(c.url)) ||
              (held += chapters.length) > _remembered)
        old,
  ];
  final left = _pathsOf(gone);
  await mangaRepository.forgetHere(gone);
  final used = _pathsOf([
    for (final manga in mangaRepository.getLocalArchive())
      if (isOpenedVideo(manga)) manga,
  ]);
  for (final path in left.difference(used)) {
    await LocalDirectoryAccess.release(path, keeping: used);
  }
  return first;
}

Set<String> _pathsOf(List<Manga> videos) => {
  for (final video in videos)
    for (final chapter in chapterRepository.getAllByMangaId(video.id))
      if (chapter.archivePath case final path?) withoutPrivate(path),
};

class OpenedVideoGone implements Exception {
  const OpenedVideoGone();

  @override
  String toString() => localizedMessage((l10n) => l10n.opened_video_gone);
}

Future<String> reachOpenedVideo(String path) async {
  if (isLentFilm(path)) return path;
  final now = await LocalDirectoryAccess.resolvedPath(path) ?? path;
  final file = await openLocalFile(now);
  return switch (file.problem) {
    null => file.path,
    .missing || .elsewhere => throw const OpenedVideoGone(),
    final problem => throw LocalFileUnavailable(problem, file.folder),
  };
}

const _subtitleEndings = {'.srt', '.ass', '.ssa', '.vtt'};

List<Track> subtitlesBeside(String path) {
  final name = p.basenameWithoutExtension(path);
  try {
    return [
      for (final file in Directory(p.dirname(path)).listSync())
        if (file is File &&
            _subtitleEndings.contains(p.extension(file.path).toLowerCase()))
          if (p.basenameWithoutExtension(file.path) case final own
              when own == name || own.startsWith('$name.'))
            Track(
              file: file.uri.toString(),
              label: own == name ? own : own.substring(name.length + 1),
            ),
    ]..sort((a, b) => a.label!.compareTo(b.label!));
  } on FileSystemException {
    return const [];
  }
}
