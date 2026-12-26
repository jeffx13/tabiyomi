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
import 'package:mangayomi/utils/client_id.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/platform_utils.dart';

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
        _byTitle.putIfAbsent(title, () => {})[url] = download;
      }
    }
  }

  final _byTitle = <String, Map<String, Download>>{};

  List<Download> putBack() {
    if (_byTitle.isEmpty) return const [];
    final there = {for (final row in downloadRepository.getAll()) row.id};
    final back = <Download>[];
    for (final manga in mangaRepository.getAll()) {
      final downloads = _byTitle[mangaIdentity(manga)];
      if (downloads == null) continue;
      for (final chapter in chapterRepository.getAllByMangaId(manga.id)) {
        final download = downloads[chapter.url];
        if (download == null || there.contains(chapter.id)) continue;
        if (download.namedById == true && download.id != chapter.id) continue;
        back.add(
          Download.fromJson(download.toJson())
            ..id = chapter.id
            ..chapter.value = chapter,
        );
      }
    }
    downloadRepository.putAllSync(back);
    for (final row in back) {
      row.chapter.saveSync();
    }
    return back;
  }
}
