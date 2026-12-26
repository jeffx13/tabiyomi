import 'dart:io';

import 'package:collection/collection.dart' show compareNatural;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/local_books/audio_tags.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';

bool isAudioTitle(Manga manga) {
  if (manga.itemType != ItemType.anime || manga.isLocalArchive != true) {
    return false;
  }
  final chapters = manga.chapters;
  return chapters.isNotEmpty &&
      chapters.every((c) => isAudioFile(c.archivePath ?? ''));
}

typedef AudioFile = ({String path, AudioTags tags});

Future<String?> sharedAlbum(List<String> paths) async {
  String? album;
  for (final path in paths) {
    final said = (await readAudioTags(File(path), picture: false)).album;
    if (said == null || (album != null && said != album)) return null;
    album = said;
  }
  return album;
}

({String? name, String? author, String? description}) describeAudio(
  List<AudioFile> files, {
  required bool loose,
}) {
  final first = files.first.tags;
  final album = files.every((f) => f.tags.album == first.album)
      ? first.album
      : null;
  return (
    name: loose
        ? first.title ?? first.album
        : album ?? (files.length == 1 ? first.title : null),
    author: first.albumArtist ?? first.artist,
    description: first.description,
  );
}

List<AudioFile> listeningOrder(Iterable<AudioFile> files) {
  final list = files.toList();
  final numbered = list.every((f) => f.tags.track != null);
  return list..sort((a, b) {
    if (numbered) {
      final disc = (a.tags.disc ?? 1).compareTo(b.tags.disc ?? 1);
      if (disc != 0) return disc;
      final track = a.tags.track!.compareTo(b.tags.track!);
      if (track != 0) return track;
    }
    return compareNatural(a.path.toLowerCase(), b.path.toLowerCase());
  });
}
