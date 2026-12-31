import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/trackers/seasons.dart';
import 'package:mangayomi/services/trackers/source_links.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/providers/tracker_sync.dart';
import 'package:mangayomi/providers/tracker_links.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/same_chapter.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_isolate_pool.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:mangayomi/services/download_manager/m3u8/m3u8_downloader.dart';
import 'package:path/path.dart' as p;

Future<void> cancelDownloads(Iterable<Chapter> chapters) async {
  final going = [
    for (final chapter in chapters)
      if (downloadRepository.getById(chapter.id!) case final record?
          when record.isDownload != true)
        chapter,
  ];
  endDownloads(going);
  final files = {
    for (final chapter in going) chapter: await chapter.downloadedFilesOnDisk(),
  };
  final ids = {for (final chapter in going) chapter.id!};
  await downloadRepository.deleteAll([...ids]);
  await DownloadQueueOrder.forget(ids);
  await _deleteLeft(files);
}

Future<void> stopDownloads(Map<Chapter, List<FileSystemEntity>> files) {
  endDownloads(files.keys);
  return _deleteLeft(files);
}

void endDownloads(Iterable<Chapter> chapters) {
  for (final Chapter(:id) in chapters) {
    DownloadGate.instance.cancel(id!);
    DownloadIsolatePool.instance.cancelTask('$id');
    DownloadIsolatePool.instance.cancelTask('m3u8_$id');
  }
}

Future<void> _deleteLeft(Map<Chapter, List<FileSystemEntity>> files) async {
  if (files.values.every((left) => left.isEmpty)) return;
  // Stopped downloads may still be writing their last files
  await Future<void>.delayed(const Duration(seconds: 1));
  for (final MapEntry(key: chapter, value: left) in files.entries) {
    if (downloadRepository.getById(chapter.id!) != null) continue;
    await chapter.deleteDownloadedEntities(left);
  }
}

extension ChapterExtension on Chapter {
  Future<bool> hasDownloadedFiles() async {
    final names = downloadNames(this);
    for (final dir in await downloadDirectories(this)) {
      for (final entity in await downloadedEntitiesIn(dir, names: names)) {
        final name = p.basename(entity.path);
        if (name.endsWith('.part') ||
            name.endsWith('.part.meta') ||
            name.startsWith('.tmp_hls_') ||
            name.endsWith('.danmaku.json') ||
            name.endsWith('_subtitles') ||
            name.endsWith(soundFolderSuffix)) {
          continue;
        }
        if (entity is File && await entity.exists()) return true;
        if (entity is Directory &&
            await entity.exists() &&
            !await entity.list().isEmpty) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> forgetLostDownload() async {
    if (downloadRepository.getById(id!)?.isDownload != true) return;
    final location = settingsRepository.currentOrNull?.downloadLocation ?? '';
    if (location.isNotEmpty && !await Directory(location).exists()) return;
    if (await hasDownloadedFiles()) return;
    await downloadRepository.delete(id!);
  }

  Future<void> deleteDownloadedFiles() async {
    final record = downloadRepository.getById(id!);
    if (record == null) return;
    await deleteDownloadedEntities(await downloadedFilesOnDisk());
    if (record.isDownload ?? false) return downloadRepository.deleteAll([id!]);
    unawaited(cancelDownloads([this]));
  }

  Future<List<FileSystemEntity>> downloadedFilesOnDisk() async {
    final record = downloadRepository.getById(id!);
    if (record == null ||
        (record.namedById == null && record.isDownload != true)) {
      return const [];
    }
    final names = downloadNames(this);
    return [
      for (final dir in await downloadDirectories(this))
        ...await downloadedEntitiesIn(dir, names: names),
    ];
  }

  Future<void> deleteDownloadedEntities(List<FileSystemEntity> entities) async {
    for (final entity in entities) {
      try {
        if (entity.existsSync()) entity.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  Future<List<FileSystemEntity>> downloadedEntitiesIn(
    Directory mangaDir, {
    DownloadNames? names,
  }) async {
    final segments = await m3u8TempDirectoriesOf(mangaDir, id);
    names ??= downloadNames(this);
    return [
      for (final name in names.files) File(p.join(mangaDir.path, name)),
      for (final name in names.folders) Directory(p.join(mangaDir.path, name)),
      ...segments,
    ].where((e) {
      // Windows drops trailing dots, "..." is the folder itself
      final base = p.basename(e.path).replaceAll(RegExp(r'[ .]+$'), '');
      return base.isNotEmpty && p.isWithin(mangaDir.path, e.path);
    }).toList();
  }

  void updateTrackChapterRead(dynamic ref) {
    if (!(ref is WidgetRef || ref is Ref || ref is ProviderContainer)) return;
    final own = manga.value!;
    final opened = mangaRepository.findById(own.id!) ?? own;
    final library = librarysOwn(this, beside: true);
    if (library == null || opened.favorite == true) _tellTrackers(ref, opened);
    if (library == null) return;
    if (library.rows.isEmpty) return _tellTrackers(ref, library.title);
    final unread = [
      for (final c in library.rows)
        if (!(c.isRead ?? false)) c,
    ];
    if (unread.isEmpty) return;
    unawaited(chapterRepository.markRead([for (final c in unread) c.id!]));
    unread.first._tellTrackers(ref, library.title);
  }

  void _tellTrackers(dynamic ref, Manga manga) {
    final updateProgressAfterReading = ref.read(
      updateProgressAfterReadingStateProvider,
    );
    if (!updateProgressAfterReading || (isExtra ?? false)) return;
    bool signedIn(int? syncId) =>
        trackRepository.findPreferenceBySyncId(syncId) != null;
    final tracks = [
      for (final track in trackRepository.getAllByMangaIdItemType(
        manga.id!,
        manga.itemType,
      ))
        if (tracksKind(track.syncId!, manga.itemType) &&
            (track.syncId != TrackerProviders.local.syncId ||
                signedIn(track.syncId)))
          track,
    ];
    if (tracks.isEmpty) return;
    // Read now, the reader or player may close before the reply
    final TrackerSync sync = ref.read(trackerSyncProvider.notifier);
    final seasons = TitleSeasons.of(manga);
    final listed = {
      for (final track in tracks)
        if (seasons.listedFor(track) != null) track.syncId!,
    };
    if (listed.isNotEmpty) {
      final TrackerLinks links = ref.read(trackerLinksProvider);
      unawaited(links.watched(manga, this, seasons, listed));
      tracks.removeWhere((track) => listed.contains(track.syncId));
    }
    final season = seasons.seasonOf(this);
    final ofSeason = {
      for (final track in tracks)
        if (season != null && track.season == season) track.syncId,
    };
    for (final track in tracks) {
      if (track.season == null && ofSeason.contains(track.syncId)) continue;
      final at = seasons.numberOn(track, this);
      if (at != null) {
        unawaited(sync.advance(track, manga.itemType, to: at.toInt()));
      }
    }

    if (!seasons.all.skip(1).contains(season)) return;
    final without = {
      for (final track in tracks)
        if (signedIn(track.syncId) &&
            !countsAllSeasons(track) &&
            !ofSeason.contains(track.syncId))
          track.syncId!,
    };
    if (without.isNotEmpty) {
      ref
          .read(trackerLinksProvider)
          .offerSeason(manga, season!, without.toList()..sort());
    }
  }
}
