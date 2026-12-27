import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';

Future<void> deleteDownloadsGoneWith(Map<String, dynamic> response) async {
  final tombstones = response['tombstones'] as Map<String, dynamic>? ?? {};
  final titles = [
    for (final id in (tombstones['manga'] as List? ?? []))
      ?mangaRepository.getByClientId(id as int),
    for (final row in (response['manga'] as List? ?? []))
      ?_movedBy(row as Map<String, dynamic>),
  ];
  final chapters = [
    for (final id in (tombstones['chapters'] as List? ?? []))
      if (chapterRepository.getByClientId(id as int) case final row?
          when !_isKept(row))
        row,
    for (final title in titles) ...chapterRepository.getAllByMangaId(title.id),
  ];
  for (final chapter in chapters) {
    if (downloadRepository.getById(chapter.id!) == null) continue;
    chapter.manga.value = mangaRepository.findById(chapter.mangaId!);
    try {
      await chapter.deleteDownloadedFiles();
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'sync_apply');
      await downloadRepository.delete(chapter.id!);
    }
  }
}

Manga? _movedBy(Map<String, dynamic> row) {
  final title = mangaRepository.getByClientId(row['clientId'] as int);
  if (title == null || (title.updatedAt ?? 0) >= (row['updatedAt'] as int)) {
    return null;
  }
  final lang = row['lang'] as String? ?? '';
  final moves =
      title.source != row['source'] || lang.isNotEmpty && title.lang != lang;
  return moves ? title : null;
}

/// The source may have removed it, so these files can be the only copy
bool _isKept(Chapter chapter) =>
    downloadRepository.getById(chapter.id!)?.isDownload == true &&
    mangaRepository.findById(chapter.mangaId!)?.isLocalArchive != true;

// Direct writes aren't recorded as local changes
void applyDeletions(Map<String, dynamic> tombstones) {
  for (final clientId in (tombstones['categories'] as List? ?? [])) {
    final row = categoryRepository.getByClientId(clientId as int);
    if (row == null) continue;
    categoryRepository.unassignSync(row.id!);
    categoryRepository.deleteSync(row.id!);
  }
  for (final clientId in (tombstones['manga'] as List? ?? [])) {
    final row = mangaRepository.getByClientId(clientId as int);
    if (row != null) mangaRepository.deleteWithChildrenSync(row.id!);
  }
  for (final clientId in (tombstones['chapters'] as List? ?? [])) {
    final row = chapterRepository.getByClientId(clientId as int);
    if (row == null || _isKept(row)) continue;
    downloadRepository.deleteSync(row.id!);
    chapterRepository.deleteSync(row.id!);
  }
  for (final clientId in (tombstones['tracks'] as List? ?? [])) {
    final row = trackRepository.getByClientId(clientId as int);
    if (row != null) trackRepository.deleteSync(row.id!);
  }
  for (final clientId in (tombstones['histories'] as List? ?? [])) {
    final row = historyRepository.getByClientId(clientId as int);
    if (row != null) historyRepository.deleteSync(row.id!);
  }
  for (final clientId in (tombstones['updates'] as List? ?? [])) {
    final row = updateRepository.getByClientId(clientId as int);
    if (row != null) updateRepository.deleteSync(row.id!);
  }
  for (final clientId in (tombstones['words'] as List? ?? [])) {
    final row = vocabularyRepository.getByClientId(clientId as int);
    if (row != null) vocabularyRepository.deleteSync(row.id!);
  }
}
