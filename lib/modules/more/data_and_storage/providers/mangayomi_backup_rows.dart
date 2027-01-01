import 'dart:io';

import 'package:collection/collection.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/custom_button.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/backup_format.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/restore_rules.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/sync_preference_repository.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/utils/client_id.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:path/path.dart' as p;

class BackupRows {
  BackupRows.of(Map<String, dynamic> backup)
    : manga = backupManga(backup),
      chapters = backupChapters(backup),
      categories = backupCategories(backup),
      tracks = (backup["tracks"] as List?)
          ?.map((e) => Track.fromJson(e)..itemType = convertToItemType(e))
          .toList(),
      trackPreferences = (backup["trackPreferences"] as List?)
          ?.map((e) => TrackPreference.fromJson(e))
          .toList(),
      history = (backup["history"] as List?)
          ?.map((e) => History.fromJson(e)..itemType = convertToItemType(e))
          .toList(),
      downloads = (backup["downloads"] as List?)
          ?.map((e) => Download.fromJson(e))
          .toList(),
      settings = (backup["settings"] as List?)
          ?.map((e) => Settings.fromJson(e))
          .toList(),
      extensions = (backup["extensions"] as List?)
          ?.map((e) => Source.fromJson(e)..itemType = convertToItemType(e))
          .toList(),
      sourcePreferences = (backup["extensions_preferences"] as List?)
          ?.map((e) => SourcePreference.fromJson(e))
          .toList(),
      sourceStringValues = (backup["extensions_string_preferences"] as List?)
          ?.map((e) => SourcePreferenceStringValue.fromJson(e))
          .toList(),
      updates = (backup["updates"] as List?)
          ?.map((e) => Update.fromJson(e))
          .toList(),
      customButtons = (backup["customButtons"] as List?)
          ?.map((e) => CustomButton.fromJson(e))
          .toList(),
      words = (backup["words"] as List?)
          ?.map((e) => VocabularyWord.fromJson(e))
          .toList(),
      picks = [
        for (final row in backup["seriesPicks"] as List? ?? const [])
          (
            mangaId: row['mangaId'] as int,
            at: row['at'] as int? ?? 0,
            choices: row['choices'] as Map,
          ),
      ],
      readingDays = (backup["readingDays"] as List?)
          ?.map((e) => ReadingDay.fromJson(e))
          .toList(),
      safetyCopy = backup['safetyCopy'] == true,
      device = backup['device'] ?? deviceKind;

  final List<Manga>? manga;
  final List<Chapter>? chapters;
  final List<Category>? categories;
  final List<Track>? tracks;
  final List<TrackPreference>? trackPreferences;
  final List<History>? history;
  final List<Download>? downloads;
  final List<Settings>? settings;
  final List<Source>? extensions;
  final List<SourcePreference>? sourcePreferences;
  final List<SourcePreferenceStringValue>? sourceStringValues;
  final List<Update>? updates;
  final List<CustomButton>? customButtons;
  final List<VocabularyWord>? words;
  final List<ReadingDay>? readingDays;

  final List<({int mangaId, int at, Map choices})> picks;

  final bool safetyCopy;

  final Object device;
}

Map<int, int> addBackupCategories(
  List<Category> categories, [
  Map<String, bool> decisions = const {},
]) {
  final dated = restoredAt(syncs: syncPreferenceRepository.isConnected);
  final here = <int, int>{};
  final existingCategories = categoryRepository.getAll();
  for (final category in categories) {
    final oldId = category.id;
    final existing = existingCategories.firstWhereOrNull(
      (c) => c.name == category.name && c.forItemType == category.forItemType,
    );
    if (existing != null) {
      if (decisions[category.name] == false) continue;
      if (oldId != null) here[oldId] = existing.id!;
      continue;
    }
    category
      ..id = null
      ..clientId = freeClientId(
        category.clientId,
        categoryRepository.getByClientId,
      )
      ..updatedAt = dated ?? category.updatedAt;
    categoryRepository.putSync(category);
    if (oldId != null) here[oldId] = category.id!;
  }
  return here;
}

int? freeClientId(int? id, Object? Function(int id) here) =>
    id == null || here(id) == null ? id : generateClientId();

Future<void> forgetDownloadsWithoutFiles(Iterable<Download> downloads) async {
  final missing = <int>[];
  for (final download in downloads) {
    if (!(download.isDownload ?? false)) continue;
    final chapter = download.chapter.value;
    if (chapter?.manga.value?.isLocalArchive ?? false) continue;
    if (chapter == null || !await chapter.hasDownloadedFiles()) {
      missing.add(download.id!);
    }
  }
  if (missing.isNotEmpty) await downloadRepository.deleteAll(missing);
}

typedef _Downloaded = ({
  Manga title,
  Map<String?, Chapter> chapters,
  Map<String, Download> downloads,
});

/// Keeps downloaded titles the backup lacks, outside the library
class DownloadsHere {
  DownloadsHere() {
    for (final download in downloadRepository.getCompleted()) {
      final chapter = chapterRepository.findByIdSync(download.id!);
      final manga = chapter?.mangaId == null
          ? null
          : mangaRepository.findById(chapter!.mangaId!);
      if (manga == null || manga.isLocalArchive == true) continue;
      if ((mangaIdentity(manga), chapter!.url) case (
        final title?,
        final url?,
      )) {
        final kept = (_byTitle[title] ??= {})[manga.id!] ??= (
          title: manga,
          chapters: {
            for (final c in chapterRepository.getAllByMangaId(manga.id))
              c.url: c,
          },
          downloads: {},
        );
        kept.chapters[url] = chapter;
        kept.downloads[url] = download;
      }
    }
  }

  /// Two sources of the same name can each have the title
  final _byTitle = <String, Map<int, _Downloaded>>{};
  final _renumbered = <(Download, Chapter)>[];

  List<Download> putBack() {
    if (_byTitle.isEmpty) return const [];
    final titles = mangaRepository.getAll().groupListsBy(mangaIdentity);
    final back = <Download>[];
    for (final MapEntry(key: identity, value: mine) in _byTitle.entries) {
      final restored = titles[identity] ?? const <Manga>[];
      final others = [
        for (final title in restored)
          if (!mine.containsKey(title.id)) title,
      ];
      for (final MapEntry(key: id, value: kept) in mine.entries) {
        final found =
            restored.firstWhereOrNull((title) => title.id == id) ??
            (others.isEmpty ? null : others.removeAt(0));
        final title = found ?? _outsideLibrary(kept.title);
        final rows = chapterRepository.getAllByMangaId(title.id);
        final chapters = {for (final chapter in rows) chapter.url: chapter};
        for (final url
            in (found == null ? kept.chapters : kept.downloads).keys) {
          chapters[url] ??= _chapterOf(title, kept.chapters[url]!);
        }
        // The downloaded files use the old name
        if (title.name != kept.title.name) {
          mangaRepository.putSync(title..name = kept.title.name);
        }
        for (final MapEntry(key: url, value: download)
            in kept.downloads.entries) {
          final named = kept.chapters[url]!;
          final chapter =
              rows.firstWhereOrNull(
                (row) => row.id == download.id && row.url == url,
              ) ??
              chapters[url]!;
          if ((chapter.name, chapter.scanlator) !=
              (named.name, named.scanlator)) {
            chapterRepository.putSync(
              chapter
                ..name = named.name
                ..scanlator = named.scanlator,
            );
          }
          if (download.id != chapter.id) _renumbered.add((download, chapter));
          back.add(
            Download.fromJson(download.toJson())
              ..id = chapter.id
              ..chapter.value = chapter,
          );
        }
      }
    }
    downloadRepository.putAllSync(back);
    for (final row in back) {
      row.chapter.saveSync();
    }
    return back;
  }

  /// Files of unnamed or same-named chapters carry the chapter id
  Future<void> renameFiles() async {
    final aside = <(FileSystemEntity, String)>[];
    void move(FileSystemEntity file, String to, {bool waits = false}) {
      try {
        final moved = file.renameSync(waits ? '$to.moved' : to);
        if (waits) aside.add((moved, to));
      } on FileSystemException catch (error) {
        AppLogger.log('restore: $to: $error', logLevel: LogLevel.warning);
      }
    }

    for (final (Download(:id, :namedById), chapter) in _renumbered) {
      final was = downloadNames(
        Chapter.fromJson(chapter.toJson())..id = id,
        namedById: namedById ?? false,
      );
      final now = downloadNames(chapter, namedById: namedById ?? false);
      if (was.folders.last == now.folders.last) continue;
      for (final folder in await downloadDirectories(chapter)) {
        String at(String name) => p.join(folder.path, name);
        for (final (i, name) in was.files.indexed) {
          final file = File(at(name));
          if (file.existsSync()) move(file, at(now.files[i]), waits: true);
        }
        for (final (i, name) in was.folders.indexed) {
          final pages = Directory(at(name));
          if (pages.existsSync()) move(pages, at(now.folders[i]), waits: true);
        }
      }
    }
    for (final (file, to) in aside) {
      move(file, to);
    }
  }

  Manga _outsideLibrary(Manga title) {
    if (mangaRepository.findById(title.id!) != null) title.id = null;
    title
      ..clientId = freeClientId(title.clientId, mangaRepository.getByClientId)
      ..favorite = false
      ..categories = []
      ..standsFor = null;
    mangaRepository.putSync(title);
    return title;
  }

  Chapter _chapterOf(Manga title, Chapter was) {
    final chapter = Chapter.fromJson(was.toJson())
      ..clientId = freeClientId(was.clientId, chapterRepository.getByClientId)
      ..mangaId = title.id
      ..manga.value = title;
    if (chapterRepository.findByIdSync(was.id!) != null) chapter.id = null;
    chapterRepository.putSync(chapter);
    chapter.manga.saveSync();
    return chapter;
  }
}
