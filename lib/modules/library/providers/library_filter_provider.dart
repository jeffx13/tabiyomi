import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/library/providers/book_progress.dart';
import 'package:mangayomi/modules/library/providers/isar_providers.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/library_updater.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/utils/pinyin.dart';
part 'library_filter_provider.g.dart';

List<T> sortByUnreadCount<T>(
  Iterable<T> values, {
  required int Function(T value) unreadCountOf,
  bool descending = false,
}) {
  final sorted = values.toList();
  final counts = <T, int>{
    for (final value in sorted) value: unreadCountOf(value),
  };
  mergeSort(
    sorted,
    compare: (a, b) {
      final aCount = counts[a]!;
      final bCount = counts[b]!;
      if (aCount == 0 && bCount != 0) return 1;
      if (bCount == 0 && aCount != 0) return -1;
      return descending ? bCount.compareTo(aCount) : aCount.compareTo(bCount);
    },
  );
  return sorted;
}

@riverpod
Stream<Set<int>> downloadedChapterIds(Ref ref) {
  return downloadRepository.watchDownloaded().map(
    (list) => list.map((d) => d.id).whereType<int>().toSet(),
  );
}

@riverpod
Stream<Map<int, Download>> pendingDownloads(Ref ref) {
  return downloadRepository.watchPending().map(
    (list) => {
      for (final d in list)
        if (d.id != null) d.id!: d,
    },
  );
}

@riverpod
Stream<Set<int>> trackedMangaIds(Ref ref) {
  return trackRepository.watchAll().map(
    (tracks) => {
      for (final t in tracks)
        if (t.onList) ?t.mangaId,
    },
  );
}

class ChapterCounts {
  late final unread = chapterRepository.unreadByTitle();
  late final all = chapterRepository.countsByTitle();
  late final newest = chapterRepository.newestUploadByTitle();
  late final started = chapterRepository.startedTitles();
  late final bookmarked = chapterRepository.bookmarkedTitles();
}

final chapterCountsProvider = Provider.autoDispose((ref) {
  ref.watch(_chapterChangesProvider);
  return ChapterCounts();
});

final _chapterChangesProvider = StreamProvider.autoDispose(
  (ref) => chapterRepository.watchChanges(pace: libraryListDelay),
);

final _sortedByProvider = Provider(
  (ref) => <(int, int?), Comparable<dynamic>>{},
);

final _keepsOrderProvider = NotifierProvider(_KeepsOrder.new);

class _KeepsOrder extends Notifier<bool> {
  @override
  bool build() {
    Timer? settle;
    ref.onDispose(() => settle?.cancel());
    ref.listen(libraryUpdateProvider, (_, now) {
      settle?.cancel();
      if (now) {
        state = true;
      } else {
        settle = Timer(libraryListDelay * 1.2, () => state = false);
      }
    });
    return ref.read(libraryUpdateProvider);
  }
}

@riverpod
List<Manga> filteredLibraryManga(
  Ref ref, {
  required List<Manga> data,
  required int downloadFilterType,
  required int unreadFilterType,
  required int startedFilterType,
  required int bookmarkedFilterType,
  required int completedFilterType,
  required int trackingFilterType,
  int finishedFilterType = 0,
  required int sortType,
  required bool reverse,
  required bool downloadedOnly,
  required String searchQuery,
  required bool ignoreFiltersOnSearch,
  required List<String> sourceIds,
  required Settings settings,
}) {
  final downloadedIds =
      ref.watch(downloadedChapterIdsProvider).asData?.value ?? const <int>{};
  final trackedIds =
      ref.watch(trackedMangaIdsProvider).asData?.value ?? const <int>{};

  final hidden = {
    for (final f in settings.filterScanlatorList ?? const <FilterScanlator>[])
      if (f.scanlators?.isNotEmpty ?? false) f.mangaId,
  };
  late final counts = ref.watch(chapterCountsProvider);
  int unreadOf(Manga manga) => isBookTitle(manga) || hidden.contains(manga.id)
      ? unreadAmount(manga, settings)
      : counts.unread[manga.id] ?? 0;

  List<Manga> mangas;

  if (searchQuery.isNotEmpty && ignoreFiltersOnSearch) {
    mangas = data
        .where((element) => _matchesSearchQuery(element, searchQuery))
        .toList();
  } else {
    late final downloaded = chapterRepository.titlesOf(downloadedIds);
    bool isDownloaded(Manga element) =>
        (element.isLocalArchive ?? false) || downloaded.contains(element.id);
    mangas = data.where((element) {
      if (downloadFilterType == 1 || downloadedOnly) {
        if (!isDownloaded(element)) return false;
      } else if (downloadFilterType == 2) {
        if (isDownloaded(element)) return false;
      }

      bool drops(int type, bool Function() isSo) =>
          type != 0 && isSo() != (type == 1);
      if (drops(unreadFilterType, () => unreadOf(element) > 0) ||
          drops(startedFilterType, () => counts.started.contains(element.id)) ||
          drops(
            bookmarkedFilterType,
            () => counts.bookmarked.contains(element.id),
          ) ||
          drops(
            completedFilterType,
            () => element.status == Status.completed,
          ) ||
          drops(
            finishedFilterType,
            () => isBookTitle(element) && isBookFinished(element.chapters),
          ) ||
          drops(trackingFilterType, () => trackedIds.contains(element.id))) {
        return false;
      }

      if (sourceIds.isNotEmpty) {
        if (element.source == null || !sourceIds.contains(element.source)) {
          return false;
        }
      }

      if (searchQuery.isNotEmpty) {
        if (!_matchesSearchQuery(element, searchQuery)) return false;
      }

      return true;
    }).toList();
  }

  final keepsOrder = ref.watch(_keepsOrderProvider);
  final sortedBy = ref.watch(_sortedByProvider);
  Comparable<dynamic> keyOf(Manga manga) {
    final known = sortedBy[(sortType, manga.id)];
    if (keepsOrder && known != null) return known;
    return sortedBy[(sortType, manga.id)] = switch (sortType) {
      1 => manga.lastRead ?? 0,
      2 => manga.lastUpdate ?? 0,
      3 => unreadOf(manga),
      4 when isBookTitle(manga) =>
        manga.chapters.map((c) => c.archivePath ?? '').toSet().length,
      4 => counts.all[manga.id] ?? 0,
      5 => counts.newest[manga.id] ?? 0,
      6 => manga.dateAdded ?? 0,
      _ => nameToSortBy(manga.name ?? ''),
    };
  }

  if (sortType == 3) {
    return sortByUnreadCount(
      mangas,
      unreadCountOf: (manga) => keyOf(manga) as int,
      descending: reverse,
    );
  }
  final keys = {for (final manga in mangas) manga: keyOf(manga)};
  mergeSort(
    mangas,
    compare: (a, b) => switch ((keys[a]!, keys[b]!)) {
      (final String x, final String y) => compareNatural(x, y),
      (final x, final y) => x.compareTo(y),
    },
  );
  return reverse ? mangas.reversed.toList() : mangas;
}

bool _matchesSearchQuery(Manga manga, String query) {
  final keywords = query
      .toLowerCase()
      .split(',')
      .map((k) => k.trim())
      .where((k) => k.isNotEmpty);

  return keywords.any(
    (keyword) =>
        (manga.name?.toLowerCase().contains(keyword) ?? false) ||
        isSpelledLike(manga.name ?? '', keyword) ||
        (manga.author?.toLowerCase().contains(keyword) ?? false) ||
        (manga.artist?.toLowerCase().contains(keyword) ?? false) ||
        (manga.source?.toLowerCase().contains(keyword) ?? false) ||
        (manga.genre?.any((g) => g.toLowerCase().contains(keyword)) ?? false),
  );
}
