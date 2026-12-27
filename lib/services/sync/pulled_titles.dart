import 'dart:math';

import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:mangayomi/services/local_books/local_sync.dart';
import 'package:mangayomi/services/sync/sync_wire_types.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';

class PulledTitles {
  PulledTitles({required this.takeIds});

  final bool takeIds;

  final _aliases = <int, int>{};

  void applyCategory(Map<String, dynamic> wire) {
    final incoming = wire['updatedAt'] as int;
    final clientId = wire['clientId'] as int;
    final name = wire['name'] as String;
    final forItemType = itemTypeFromWire(wire['forItemType'] as String);
    final existing =
        categoryRepository.getByClientId(clientId) ??
        categoryRepository
            .getByItemType(forItemType)
            .where((c) => c.name == name)
            .firstOrNull;
    // Always take the lower id, or two devices swap ids forever
    final previous = existing?.clientId;
    final id = previous == null || takeIds ? clientId : min(previous, clientId);
    if (previous != null && previous != clientId) {
      _aliases[id == previous ? clientId : previous] = id;
    }
    final newer = existing == null || (existing.updatedAt ?? 0) < incoming;
    if (!newer && id == previous) return;
    final category =
        existing ?? Category(name: '', forItemType: ItemType.manga);
    if (newer) {
      category
        ..name = name
        ..forItemType = forItemType
        ..pos = wire['pos'] as int?
        ..hide = wire['hide'] as bool?
        ..shouldUpdate = wire['shouldUpdate'] as bool?;
    }
    categoryRepository.putSync(
      category
        ..clientId = id
        ..updatedAt = newer && id == clientId
            ? incoming
            : DateTime.now().millisecondsSinceEpoch,
    );
  }

  void applyTitle(Map<String, dynamic> wire) {
    final incoming = wire['updatedAt'] as int;
    final clientId = wire['clientId'] as int;
    var existing = mangaRepository.getByClientId(clientId);
    final link = wire['link'] as String? ?? '';
    final itemType = itemTypeFromWire(wire['itemType'] as String);
    final isLocal = wire['isLocalArchive'] == true && wire['source'] == 'local';
    if (isLocal) {
      if (existing == null) {
        final rows = mangaRepository.getLocalByItemType(itemType);
        final match = wire['localKey'] == ''
            ? link
            : matchLocalTitle(link, [for (final m in rows) m.link ?? '']);
        existing = rows.where((m) => m.link == match).firstOrNull;
      }
      if (existing == null && wire['favorite'] != true) return;
    } else if (existing == null && link.isNotEmpty) {
      existing = mangaRepository.findBySourceLinkAndItemType(
        wire['source'] as String?,
        wire['lang'] as String?,
        link,
        itemType,
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final older = existing != null && (existing.updatedAt ?? 0) >= incoming;
    final met = existing != null && existing.clientId != clientId;
    final theirs = {
      for (final id in (wire['categoryClientIds'] as List? ?? []).cast<int>())
        ?_categoryByClientId(id)?.id,
    };
    final categories = {...theirs, if (met) ...?existing.categories};
    if (existing != null) {
      final ours = existing.favorite == true;
      final rescued = met && ours != (wire['favorite'] == true);
      if (rescued ? ours : older) {
        final ids = joinTrackerIds(
          existing.trackerIds,
          wire['trackerIds'] as String?,
        );
        final learned = ids != existing.trackerIds;
        if (!met && !learned) return;
        if (learned ||
            rescued ||
            categories.length > (existing.categories?.length ?? 0)) {
          existing.updatedAt = now;
        }
        existing.trackerIds = ids;
        if (met) {
          if (takeIds) existing.clientId = clientId;
          existing.categories = [...categories];
        }
        mangaRepository.putSync(existing);
        return;
      }
    }

    final manga =
        existing ??
        Manga(
          source: null,
          author: null,
          artist: null,
          genre: null,
          imageUrl: null,
          lang: null,
          link: null,
          name: null,
          status: Status.unknown,
          description: null,
          sourceId: null,
        );
    final was = (
      name: manga.name,
      source: manga.source,
      lang: manga.lang,
      link: manga.link,
    );
    final sent = wire['lang'] as String?;
    final lang = (sent ?? '').isEmpty ? manga.lang ?? sent : sent;
    if (manga.source != wire['source'] || manga.lang != lang) {
      manga
        ..sourceId = null
        ..nextUpdate = null;
    }
    // Default missing fields, other apps omit some and screens crash
    manga
      ..clientId = clientId
      ..source = wire['source'] as String?
      ..link = isLocal && existing != null && isLocalTitle(existing)
          ? existing.link
          : wire['link'] as String?
      ..itemType = itemType
      ..name = _hasDownloads(existing) ? manga.name : wire['name'] as String?
      ..imageUrl = wire['imageUrl'] as String?
      ..description = wire['description'] as String?
      ..author = wire['author'] as String?
      ..artist = wire['artist'] as String?
      ..status = statusFromWire(wire['status'] as String?)
      ..genre = (wire['genre'] as List?)?.cast<String>() ?? []
      ..lang = lang
      ..lastUpdate = wire['lastUpdate'] as int?
      ..favorite = wire['favorite'] as bool? ?? false
      ..dateAdded = wire['dateAdded'] as int?
      ..lastRead = max(manga.lastRead ?? 0, wire['lastRead'] as int? ?? 0)
      ..isLocalArchive = wire['isLocalArchive'] as bool? ?? false
      ..customCoverFromTracker = wire['customCoverFromTracker'] as String?
      ..updatedAt = older || categories.length > theirs.length ? now : incoming;
    if (wire['categoryClientIds'] != null) manga.categories = [...categories];
    if (wire.containsKey('releasePlan')) {
      manga.releasePlan = wire['releasePlan'] as String?;
    }
    manga.seasons = wire['seasons'] as String? ?? manga.seasons;
    if (wire.containsKey('trackerIds')) {
      final ids = wire['trackerIds'] as String?;
      manga.trackerIds = joinTrackerIds(ids, manga.trackerIds);
      if (manga.trackerIds != ids) manga.updatedAt = now;
    }
    mangaRepository.putSync(manga);
    if ((was.source, was.lang, was.link) !=
        (manga.source, manga.lang, manga.link)) {
      readingDayRepository.followTitleSync(was, manga, ownOnly: true);
    }
  }

  late final Set<int?> _downloaded = {
    for (final chapter in chapterRepository.getAllByIds([
      for (final record in downloadRepository.getAll()) record.id!,
    ]))
      chapter?.mangaId,
  };

  bool _hasDownloads(Manga? title) =>
      title != null && _downloaded.contains(title.id);

  Category? _categoryByClientId(int clientId) {
    var id = clientId;
    for (var hops = 0; hops <= _aliases.length; hops++) {
      final category = categoryRepository.getByClientId(id);
      if (category != null) return category;
      final next = _aliases[id];
      if (next == null) return null;
      id = next;
    }
    return null;
  }
}
