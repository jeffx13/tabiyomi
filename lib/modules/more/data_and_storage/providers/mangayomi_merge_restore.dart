import 'package:collection/collection.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_format.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/mangayomi_backup_rows.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/restore_rules.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/sync_preference_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/services/local_books/local_sync.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';

Map<int, int> mergeBackupRows(
  BackupRows rows, {
  required Map<String, bool> categoryDecisions,
  required Map<String, int> sourceDecisions,
}) {
  final BackupRows(
    :manga,
    :chapters,
    :categories,
    :history,
    :updates,
    :tracks,
  ) = rows;
  final now = DateTime.now().millisecondsSinceEpoch;
  final dated = restoredAt(syncs: syncPreferenceRepository.isConnected);
  final oldToNewCategoryId = categories == null
      ? <int, int>{}
      : addBackupCategories(categories, categoryDecisions);

  final oldToNewMangaId = <int, int>{};
  if (manga != null) {
    final existingManga = ExistingMangaIndex();
    final installed = {
      for (final kind in ItemType.values) kind: installedSourcesFor(kind),
    };
    final added = <Manga>[];
    for (final tempManga in manga) {
      final oldId = tempManga.id;
      final source = sourceHereOf(
        tempManga,
        sourceDecisions,
        installed[tempManga.itemType]!,
      );
      final existing = existingManga.find(tempManga, source);
      final remappedCategories = (tempManga.categories ?? [])
          .map((id) => oldToNewCategoryId[id])
          .whereType<int>()
          .toList();
      if (existing != null) {
        final becomesFavorite = takesBackupFavorite(
          backupFavorite: tempManga.favorite ?? false,
          existingFavorite: existing.favorite == true,
          backupUpdatedAt: tempManga.updatedAt ?? 0,
          existingUpdatedAt: existing.dateAdded == null
              ? 0
              : existing.updatedAt ?? 0,
          isLocal: existing.isLocalArchive == true,
        );
        final categories = {
          ...?existing.categories,
          ...remappedCategories,
        }.toList();
        final filled = _fillIn(existing, tempManga);
        if (filled ||
            becomesFavorite ||
            categories.length != (existing.categories?.length ?? 0)) {
          existing.updatedAt = now;
        }
        if ((tempManga.lastRead ?? 0) > (existing.lastRead ?? 0)) {
          existing.lastRead = tempManga.lastRead;
        }
        if (becomesFavorite) {
          existing
            ..favorite = true
            ..dateAdded ??= tempManga.dateAdded;
        }
        existing.categories = categories;
        mangaRepository.putSync(existing);
        if (oldId != null) oldToNewMangaId[oldId] = existing.id!;
        continue;
      }
      tempManga
        ..id = null
        ..clientId = freeClientId(
          tempManga.clientId,
          mangaRepository.getByClientId,
        )
        ..updatedAt = dated ?? tempManga.updatedAt
        ..categories = remappedCategories
        ..sourceId = source?.id
        ..source = source?.name ?? tempManga.source
        ..lang = source?.lang ?? tempManga.lang;
      mangaRepository.putSync(tempManga);
      added.add(tempManga);
      if (oldId != null) oldToNewMangaId[oldId] = tempManga.id!;
    }
    // Needs all new ids first, a title may come after its copy
    for (final copy in added) {
      if (copy.standsFor case final id?) {
        mangaRepository.putSync(copy..standsFor = oldToNewMangaId[id]);
      }
    }
  }

  final oldToNewChapterId = <int, int>{};
  if (chapters != null) {
    final chapterIndexByMangaId = <int, _MangaChapterIndex>{};
    for (final tempChapter in chapters) {
      final newMangaId = tempChapter.mangaId != null
          ? oldToNewMangaId[tempChapter.mangaId]
          : null;
      if (newMangaId == null) continue;
      final index = chapterIndexByMangaId.putIfAbsent(
        newMangaId,
        () => _MangaChapterIndex.fromChapters(
          chapterRepository.getAllByMangaId(newMangaId),
        ),
      );
      final existingChapter = index.findMatch(tempChapter);
      if (existingChapter != null) {
        final takesPath =
            (existingChapter.archivePath ?? '').isEmpty &&
            (tempChapter.archivePath ?? '').isNotEmpty;
        if (takesPath) existingChapter.archivePath = tempChapter.archivePath;
        if (reconcileChapterReadingState(existingChapter, tempChapter) ||
            takesPath) {
          chapterRepository.putSync(existingChapter..updatedAt = now);
        }
        if (tempChapter.id != null && existingChapter.id != null) {
          oldToNewChapterId[tempChapter.id!] = existingChapter.id!;
        }
        continue;
      }
      final mangaRef = mangaRepository.findById(newMangaId);
      if (mangaRef == null) continue;
      final oldId = tempChapter.id;
      tempChapter
        ..id = null
        ..clientId = freeClientId(
          tempChapter.clientId,
          chapterRepository.getByClientId,
        )
        ..updatedAt = dated ?? tempChapter.updatedAt
        ..mangaId = newMangaId;
      chapterRepository.putSync(tempChapter..manga.value = mangaRef);
      tempChapter.manga.saveSync();
      index.add(tempChapter);
      if (oldId != null) oldToNewChapterId[oldId] = tempChapter.id!;
    }
  }

  if (history != null) {
    final historyByMangaId = <int, List<History>>{};
    for (final tempHistory in history) {
      final newChapterId = tempHistory.chapterId != null
          ? oldToNewChapterId[tempHistory.chapterId]
          : null;
      final newMangaId = tempHistory.mangaId != null
          ? oldToNewMangaId[tempHistory.mangaId]
          : null;
      if (newChapterId == null || newMangaId == null) continue;
      final chapterRef = chapterRepository.findByIdSync(newChapterId);
      if (chapterRef == null) continue;

      final existingList = historyByMangaId.putIfAbsent(
        newMangaId,
        () => historyRepository.getAllByMangaId(newMangaId).toList(),
      );
      final existing = _pickHistoryToMerge(existingList, newChapterId);
      if (existing != null) {
        final existingTime = existing.readingTimeSeconds ?? 0;
        final incomingTime = tempHistory.readingTimeSeconds ?? 0;
        final mergedTime = incomingTime > existingTime
            ? incomingTime
            : existingTime;
        final incomingIsNewer = _isIncomingNewer(
          existingUpdatedAt: existing.updatedAt,
          existingDate: existing.date,
          incomingUpdatedAt: tempHistory.updatedAt,
          incomingDate: tempHistory.date,
        );
        if (incomingIsNewer) {
          existing
            ..mangaId = newMangaId
            ..chapterId = newChapterId
            ..chapter.value = chapterRef
            ..date = tempHistory.date ?? existing.date
            ..updatedAt = now
            ..readingTimeSeconds = mergedTime
            ..offContinue = tempHistory.offContinue
            ..offHistory = tempHistory.offHistory
            ..again = tempHistory.again;
          historyRepository.putSync(existing);
          existing.chapter.saveSync();
        } else if (mergedTime > existingTime) {
          existing.readingTimeSeconds = mergedTime;
          historyRepository.putSync(existing);
        }
        continue;
      }

      tempHistory
        ..id = null
        ..clientId = freeClientId(
          tempHistory.clientId,
          historyRepository.getByClientId,
        )
        ..updatedAt = dated ?? tempHistory.updatedAt
        ..mangaId = newMangaId
        ..chapterId = newChapterId;
      historyRepository.putSync(tempHistory..chapter.value = chapterRef);
      tempHistory.chapter.saveSync();
      existingList.add(tempHistory);
    }
  }

  if (updates != null) {
    final updatesByMangaAndName = <int, Map<String, Update>>{};
    for (final tempUpdate in updates) {
      final newMangaId = tempUpdate.mangaId != null
          ? oldToNewMangaId[tempUpdate.mangaId]
          : null;
      final chapterName = tempUpdate.chapterName;
      if (newMangaId == null || chapterName == null) continue;
      final chapter = chapterRepository.findByMangaIdAndName(
        newMangaId,
        chapterName,
      );
      if (chapter == null) continue;

      final existingByName = updatesByMangaAndName.putIfAbsent(
        newMangaId,
        () => {
          for (final u in updateRepository.getAllByMangaId(newMangaId))
            if (u.chapterName != null) u.chapterName!: u,
        },
      );
      final existing = existingByName[chapterName];
      if (existing != null) {
        if (_isIncomingNewer(
          existingUpdatedAt: existing.updatedAt,
          existingDate: existing.date,
          incomingUpdatedAt: tempUpdate.updatedAt,
          incomingDate: tempUpdate.date,
        )) {
          existing
            ..date = tempUpdate.date ?? existing.date
            ..updatedAt = now
            ..chapter.value = chapter;
          updateRepository.putSync(existing);
          existing.chapter.saveSync();
        }
        continue;
      }

      tempUpdate
        ..id = null
        ..clientId = freeClientId(
          tempUpdate.clientId,
          updateRepository.getByClientId,
        )
        ..updatedAt = dated ?? tempUpdate.updatedAt
        ..mangaId = newMangaId;
      updateRepository.putSync(tempUpdate..chapter.value = chapter);
      tempUpdate.chapter.saveSync();
      existingByName[chapterName] = tempUpdate;
    }
  }

  if (tracks != null) {
    for (final tempTrack in tracks) {
      final newMangaId = tempTrack.mangaId != null
          ? oldToNewMangaId[tempTrack.mangaId]
          : null;
      if (newMangaId == null) continue;
      final existing = trackRepository.findBySyncIdAndMangaId(
        tempTrack.syncId,
        newMangaId,
        season: tempTrack.season,
      );
      if (existing != null) continue;
      tempTrack
        ..id = null
        ..clientId = freeClientId(
          tempTrack.clientId,
          trackRepository.getByClientId,
        )
        ..updatedAt = dated ?? tempTrack.updatedAt
        ..mangaId = newMangaId;
      trackRepository.putSync(tempTrack);
    }
  }
  return oldToNewMangaId;
}

bool _fillIn(Manga here, Manga other) {
  final ids = joinTrackerIds(here.trackerIds, other.trackerIds);
  var filled = ids != here.trackerIds;
  here.trackerIds = ids;
  if (here.releasePlan == null && other.releasePlan != null) {
    here.releasePlan = other.releasePlan;
    filled = true;
  }
  if (here.seasons == null && other.seasons != null) {
    here.seasons = other.seasons;
    filled = true;
  }
  if (here.customCoverImage == null &&
      here.customCoverFromTracker == null &&
      other.coverStamp == null &&
      (other.customCoverImage != null ||
          other.customCoverFromTracker != null)) {
    here
      ..customCoverImage = other.customCoverImage
      ..customCoverFromTracker = other.customCoverFromTracker;
    filled = true;
  }
  return filled;
}

History? _pickHistoryToMerge(List<History> entries, int chapterId) {
  if (entries.isEmpty) return null;
  final byChapter = entries.firstWhereOrNull((h) => h.chapterId == chapterId);
  if (byChapter != null) return byChapter;
  return entries.reduce(
    (best, current) =>
        _isIncomingNewer(
          existingUpdatedAt: best.updatedAt,
          existingDate: best.date,
          incomingUpdatedAt: current.updatedAt,
          incomingDate: current.date,
        )
        ? current
        : best,
  );
}

bool _isIncomingNewer({
  required int? existingUpdatedAt,
  required String? existingDate,
  required int? incomingUpdatedAt,
  required String? incomingDate,
}) {
  final existingTs = existingUpdatedAt ?? 0;
  final incomingTs = incomingUpdatedAt ?? 0;
  if (existingTs > 0 && incomingTs > 0 && existingTs != incomingTs) {
    return incomingTs > existingTs;
  }
  final existingEffective = existingTs > 0
      ? existingTs
      : (int.tryParse(existingDate ?? '') ?? 0);
  final incomingEffective = incomingTs > 0
      ? incomingTs
      : (int.tryParse(incomingDate ?? '') ?? 0);
  if (incomingEffective != existingEffective) {
    return incomingEffective > existingEffective;
  }
  return (int.tryParse(incomingDate ?? '') ?? 0) >
      (int.tryParse(existingDate ?? '') ?? 0);
}

class _MangaChapterIndex {
  _MangaChapterIndex();

  final Map<String, Chapter> _byUrl = {};
  final Map<(String, String), Chapter> _byNameAndScanlator = {};
  final Map<String, Chapter> _byName = {};
  final List<Chapter> _books = [];
  var _local = false;

  factory _MangaChapterIndex.fromChapters(List<Chapter> chapters) {
    final index = _MangaChapterIndex();
    for (final chapter in chapters) {
      index.add(chapter);
    }
    return index;
  }

  void add(Chapter chapter) {
    if ((chapter.archivePath ?? '').isNotEmpty) _local = true;
    final url = chapter.url;
    if (url != null && url.isNotEmpty) {
      _byUrl.putIfAbsent(url, () => chapter);
    }
    final name = chapter.name;
    if (name != null && name.isNotEmpty) {
      final scanlator = (chapter.scanlator ?? '').trim();
      _byNameAndScanlator.putIfAbsent((name, scanlator), () => chapter);
      _byName.putIfAbsent(name, () => chapter);
    }
    _books.add(chapter);
  }

  Chapter? findMatch(Chapter incoming) {
    if (_local || (incoming.archivePath ?? '').isNotEmpty) {
      final id = matchLocalChapter(
        [
          for (final c in _books)
            (
              id: c.id!,
              path: c.archivePath ?? '',
              url: c.url ?? '',
              name: c.name ?? '',
            ),
        ],
        path: incoming.archivePath ?? '',
        url: incoming.url ?? '',
        name: incoming.name ?? '',
      );
      return _books.where((c) => c.id == id).firstOrNull;
    }
    final url = incoming.url;
    if (url != null && url.isNotEmpty) {
      return _byUrl[url];
    }
    final name = incoming.name;
    if (name != null && name.isNotEmpty) {
      final scanlator = (incoming.scanlator ?? '').trim();
      final exact = _byNameAndScanlator[(name, scanlator)];
      if (exact != null) return exact;
      if (scanlator.isEmpty) {
        return _byName[name];
      }
      return _byNameAndScanlator[(name, '')];
    }
    return null;
  }
}
