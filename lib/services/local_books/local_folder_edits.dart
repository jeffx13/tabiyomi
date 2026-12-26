library;

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/book_voice/book_voice.dart';
import 'package:mangayomi/services/local_books/local_file_classifier.dart';
import 'package:mangayomi/services/local_books/local_identity.dart';

Future<List<Manga>> _titlesIn(String folder) async => [
  for (final m in await mangaRepository.getAllLocal())
    if (folderOf(m.link ?? '') == folder) m,
];

Future<int> countFolderTitles(String folder) async =>
    (await _titlesIn(folder)).length;

bool titleHasProgress(Manga manga, Iterable<Chapter> chapters) =>
    (manga.lastRead ?? 0) > 0 || chapters.any(isChapterTouched);

bool isChapterTouched(Chapter c) => chapterHasProgress(
  isRead: c.isRead,
  lastPageRead: c.lastPageRead,
  position: c.position,
  annotations: c.annotations,
  isBookmarked: c.isBookmarked,
);

Future<void> renameFolderRows(String from, String to) async {
  final sound = <(int, String)>{};
  await mangaRepository.writeTransactionAsync(() async {
    final mangas = await _titlesIn(from);
    if (mangas.isEmpty) return;
    final moved = <Chapter>[];
    for (final c in await chapterRepository.getAllByMangaIds(
      mangas.map((m) => m.id),
    )) {
      final path = c.archivePath ?? '';
      if (path.isEmpty) continue;
      if (isAudioFile(path)) sound.add((c.mangaId!, path));
      moved.add(c..archivePath = rebaseFolder(path, from, to));
    }
    for (final m in mangas) {
      await mangaRepository.putAsync(m..link = rebaseFolder(m.link!, from, to));
    }
    await chapterRepository.putAllAsync(moved);
  });
  for (final (title, path) in sound) {
    BookVoice.instance.moved(title, path, rebaseFolder(path, from, to));
  }
}

Future<List<Manga>> _unused(Iterable<Manga> titles) async {
  final outside = titles.where((m) => m.favorite != true).toList();
  if (outside.isEmpty) return outside;
  final byTitle = <int?, List<Chapter>>{};
  for (final c in await chapterRepository.getAllByMangaIds(
    outside.map((m) => m.id),
  )) {
    byTitle.putIfAbsent(c.mangaId, () => []).add(c);
  }
  return [
    for (final m in outside)
      if (!titleHasProgress(m, byTitle[m.id] ?? const [])) m,
  ];
}

Future<void> forgetUnusedTitles(String folder) async {
  final wipe = await _unused(await _titlesIn(folder));
  if (wipe.isNotEmpty) await mangaRepository.wipeMangas(wipe);
}

Future<bool> nothingToLose() async {
  if (mangaRepository.countFavorites() > 0) return false;
  final files = mangaRepository.getLocalArchive();
  final ids = {for (final manga in files) manga.id};
  if (historyRepository.getAll().any((row) => !ids.contains(row.mangaId)) ||
      trackRepository.getAll().any((row) => !ids.contains(row.mangaId))) {
    return false;
  }
  final local = [
    for (final manga in files)
      if (manga.source != openedVideoSource) manga,
  ];
  return local.every((m) => m.source == 'local') &&
      (await _unused(local)).length == local.length;
}
