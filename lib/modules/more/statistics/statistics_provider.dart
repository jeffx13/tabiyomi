import 'dart:math';

import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/book_progress.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'statistics_provider.g.dart';

class StatisticsData {
  final int totalItems;
  final int totalChapters;
  final int readChapters;
  final int completedItems;
  final int downloadedItems;
  final int totalReadingTimeSeconds;

  final int libraryReadingTimeSeconds;

  const StatisticsData({
    required this.totalItems,
    required this.totalChapters,
    required this.readChapters,
    required this.completedItems,
    required this.downloadedItems,
    required this.totalReadingTimeSeconds,
    required this.libraryReadingTimeSeconds,
  });
}

@riverpod
Future<StatisticsData> getStatistics(
  Ref ref, {
  required ItemType itemType,
}) async {
  // Count in Isar, loading all chapters runs Android out of memory

  final totalItems = await mangaRepository.countFavoritesByItemType(itemType);

  final totalChapters = await chapterRepository.countByFavoriteItemType(
    itemType,
  );

  final readChapters = await chapterRepository.countReadByFavoriteItemType(
    itemType,
  );

  final downloadedCount = await downloadRepository
      .countDownloadedByFavoriteItemType(itemType);

  final completedFavouriteIds = await mangaRepository.getCompletedFavoriteIds(
    itemType,
  );

  final finished = await Future.wait([
    for (final id in completedFavouriteIds)
      () async {
        final total = await chapterRepository.countedByMangaIdAsync(id);
        if (total == 0) return null;
        return await chapterRepository.countUnreadByMangaId(id) == 0
            ? id
            : null;
      }(),
  ]);
  final completedItems = {
    ...finished.nonNulls,
    if (itemType == ItemType.novel)
      for (final m in mangaRepository.getFavoritesByItemType(itemType))
        if (isBookTitle(m) && isBookFinished(m.chapters)) m.id!,
  }.length;

  final totalReadingTimeSeconds = await readingSeconds(itemType);
  final libraryReadingTimeSeconds = await readingSeconds(
    itemType,
    inLibrary: true,
  );

  return StatisticsData(
    totalItems: totalItems,
    totalChapters: totalChapters,
    readChapters: readChapters,
    completedItems: completedItems,
    downloadedItems: downloadedCount,
    totalReadingTimeSeconds: totalReadingTimeSeconds,
    libraryReadingTimeSeconds: libraryReadingTimeSeconds,
  );
}

Future<int> readingSeconds(ItemType itemType, {bool inLibrary = false}) async {
  final times = await historyRepository.getReadingTimesByItemType(
    itemType,
    inLibrary: inLibrary,
  );
  final here = times.fold<int>(0, (sum, v) => sum + (v ?? 0));
  return inLibrary ? here : here + _secondsKept(itemType);
}

int _secondsKept(ItemType itemType) {
  final most = <(String?, String, String, int?), int>{};
  for (final row in readingDayRepository.keptOf(itemType)) {
    final link = row.link ?? '';
    final title = (
      row.source,
      row.lang,
      link,
      link.isEmpty ? row.clientId : null,
    );
    most[title] = max(most[title] ?? 0, row.seconds);
  }
  var kept = 0;
  for (final MapEntry(key: (source, lang, link, ownId), value: seconds)
      in most.entries) {
    final back = ownId != null
        ? mangaRepository.getByClientId(ownId)
        : mangaRepository.findBySourceLinkAndItemType(
            source,
            lang,
            link,
            itemType,
          );
    final own = back == null
        ? null
        : historyRepository.findFirstByMangaId(back.id);
    kept += max(0, seconds - (own?.readingTimeSeconds ?? 0));
  }
  return kept;
}
