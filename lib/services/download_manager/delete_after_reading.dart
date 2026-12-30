import 'dart:convert';
import 'dart:io';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/reader/chapter_progress.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/whole_file.dart';

Chapter? chapterToDeleteAfterReading(
  List<Chapter> readingOrder,
  Chapter current, {
  required int slot,
  required bool deleteBookmarked,
}) {
  final Chapter target;
  if (slot <= 0) {
    target = current;
  } else {
    final index = readingOrder.indexWhere((c) => c.id == current.id);
    if (index - slot < 0) return null;
    target = readingOrder[index - slot];
    final kind = current.manga.value?.itemType ?? ItemType.manga;
    if (!isFinished(kind, target)) return null;
  }
  if (!deleteBookmarked && (target.isBookmarked ?? false)) return null;
  return target;
}

void queueDeleteAfterReading(Chapter finished) {
  final settings = settingsRepository.current;
  final manga = finished.manga.value;
  if (settings.deleteDownloadAfterReading != true || manga == null) return;
  final target = chapterToDeleteAfterReading(
    manga.wholeReadingOrder(current: finished),
    finished,
    slot: settings.deleteAfterReadingSlot ?? 0,
    deleteBookmarked: settings.deleteBookmarkedAfterReading ?? false,
  );
  if (target != null) PendingDownloadDeletions.add(target);
}

/// Saved to a file, iOS may kill the app before the reader closes
class PendingDownloadDeletions {
  PendingDownloadDeletions._();

  static final Map<int, Chapter> _chapters = {};
  static File? _file;

  static void load(File file) {
    _file = file;
    try {
      for (final id in jsonDecode(file.readAsStringSync()) as List) {
        final chapter = chapterRepository.findByIdSync(id as int);
        if (chapter?.isRead == true) add(chapter!);
      }
    } on PathNotFoundException {
      return;
    } catch (error) {
      AppLogger.log('pending deletions: $error', logLevel: LogLevel.warning);
    }
  }

  static void _keep() {
    try {
      _file?.writeWholeStringSync(jsonEncode(_chapters.keys.toList()));
    } catch (error) {
      AppLogger.log('pending deletions: $error', logLevel: LogLevel.warning);
    }
  }

  static Iterable<Chapter> get chapters => _chapters.values;

  static void add(Chapter chapter) {
    final id = chapter.id;
    if (id == null || _chapters.containsKey(id)) return;
    _chapters[id] = chapter;
    _keep();
  }

  static Future<void> flush({
    Chapter? open,
    Future<void> Function(Chapter chapter)? delete,
  }) async {
    final chapters = [
      for (final chapter in _chapters.values)
        if (chapter.id != open?.id) chapter,
    ];
    if (chapters.isEmpty) return;
    _chapters.removeWhere((id, _) => id != open?.id);
    final bookmarkedToo =
        settingsRepository.current.deleteBookmarkedAfterReading ?? false;
    for (final chapter in chapters) {
      try {
        if (!bookmarkedToo &&
            (chapterRepository.findByIdSync(chapter.id!)?.isBookmarked ??
                false)) {
          continue;
        }
        await (delete ?? (c) => c.deleteDownloadedFiles())(chapter);
      } catch (error) {
        AppLogger.log(
          'Deleting the download of chapter ${chapter.id} failed: $error',
          logLevel: LogLevel.warning,
        );
      }
    }
    _keep();
  }
}
