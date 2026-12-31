import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/book_annotation.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/migration/models/mass_migration_models.dart';
import 'package:mangayomi/modules/title/providers/isar_providers.dart';
import 'package:mangayomi/repositories/changed_part_repository.dart';
import 'package:mangayomi/repositories/chapter_consolidation.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_merge.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/listed_chapters.dart';
import 'package:mangayomi/services/local_books/local_titles.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/services/same_chapter.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/utils/chapter_order.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/services/releases/release_outlook.dart';

bool hasDownloadsToLose(Manga manga) {
  final ids = [for (final c in manga.chapters) ?c.id];
  return ids.isNotEmpty &&
      downloadRepository.getDownloadedIdsAmong(ids).isNotEmpty;
}

Future<void> migrateLibraryItem({
  required WidgetRef ref,
  required Manga oldManga,
  required MManga selectedManga,
  required MManga preview,
  required Source destinationSource,
}) async {
  if (preview.chapters?.isEmpty ?? true) {
    throw localizedMessage(
      (l10n) => oldManga.itemType == ItemType.anime
          ? l10n.mass_migration_no_destination_episodes
          : l10n.mass_migration_no_destination_chapters,
    );
  }
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final id = oldManga.id!;
  // Find old files before the source changes, delete only after commit
  final oldFiles = <Chapter, List<FileSystemEntity>>{};
  for (final chapter in chapterRepository.getAllByMangaId(id)) {
    oldFiles[chapter] = await chapter.downloadedFilesOnDisk();
  }
  final title = await mangaRepository.writeTransaction(() {
    // Re-read it, saving the stale copy would undo changes made since
    final title = mangaRepository.getById(id);
    final migrationSnapshot = _captureMigrationSnapshot(title);
    _takeOver(title, selectedManga, preview, destinationSource);
    _restoreMigrationProgress(oldManga: title, snapshot: migrationSnapshot);
    return title;
  });
  for (final e in oldFiles.entries) {
    await e.key.deleteDownloadedEntities(e.value);
  }
  await stopDownloads({
    for (final e in oldFiles.entries)
      if (isDownloadScheduled(e.key.id)) e.key: e.value,
  });
  final twins = [
    for (final t in mangaRepository.titlesAt(destinationSource, {
      ?selectedManga.link,
      ?title.link,
    }))
      if (t.id != id) t.id!,
  ];
  if (twins.isNotEmpty) await mergeTitles(id, twins);
  container.read(updateErrorsProvider.notifier).remove(id);
  container.invalidate(getMangaDetailStreamProvider(mangaId: id));
}

class _MigrationSnapshot {
  const _MigrationSnapshot({
    required this.chaptersProgress,
    required this.sourceTitle,
    required this.source,
    required this.lang,
    required this.link,
    this.historyChapter,
    this.historyDate,
    this.offContinue,
    this.offHistory,
    this.again,
    this.readingSeconds = 0,
  });

  final List<Chapter> chaptersProgress;

  final String sourceTitle;

  final String? source, lang, link;

  final Chapter? historyChapter;
  final String? historyDate;
  final bool? offContinue, offHistory, again;
  final int readingSeconds;
}

_MigrationSnapshot _captureMigrationSnapshot(Manga oldManga) {
  final chaptersProgress = <Chapter>[];
  final sourceTitle = oldManga.name ?? '';

  final histories = historyRepository.getAllByMangaIdSortedByDate(oldManga.id);
  final last = histories.lastOrNull;
  final historyChapter = last?.chapter.value;
  for (final history in histories) {
    historyRepository.deleteSync(history.id!);
    changedPartRepository.recordRemoval(
      ActionType.removeHistory,
      history.id,
      history.clientId,
    );
  }
  for (final update in updateRepository.getByMangaIds([oldManga.id!])) {
    updateRepository.deleteSync(update.id!);
    changedPartRepository.recordRemoval(
      ActionType.removeUpdate,
      update.id,
      update.clientId,
    );
  }

  for (final chapter in chapterRepository.getAllByMangaId(oldManga.id)) {
    chaptersProgress.add(chapter);
    downloadRepository.deleteSync(chapter.id!);
    chapterRepository.deleteSync(chapter.id!);
    changedPartRepository.recordRemoval(
      ActionType.removeChapter,
      chapter.id,
      chapter.clientId,
    );
  }

  return _MigrationSnapshot(
    chaptersProgress: chaptersProgress,
    sourceTitle: sourceTitle,
    source: oldManga.source,
    lang: oldManga.lang,
    link: oldManga.link,
    historyChapter: historyChapter,
    historyDate: last?.date,
    offContinue: last?.offContinue,
    offHistory: last?.offHistory,
    again: last?.again,
    readingSeconds: histories.map((h) => h.readingTimeSeconds ?? 0).sum,
  );
}

void _takeOver(Manga title, MManga picked, MManga preview, Source source) {
  title
    ..name = picked.name
    ..link = picked.link
    ..imageUrl = picked.imageUrl
    ..lang = source.lang
    ..source = source.name
    ..sourceId = source.id;
  describeTitle(title, preview, source, rename: true);
  final now = DateTime.now().millisecondsSinceEpoch;
  title
    ..isLocalArchive = false
    ..nextUpdate = statedNextUpdate(preview)
    ..lastUpdate = now
    ..updatedAt = now;

  // Only scanned covers have a stamp, a hand-picked cover stays
  if (title.coverStamp != null && (title.imageUrl ?? '').isNotEmpty) {
    title
      ..customCoverImage = null
      ..coverStamp = null;
  }

  final mangaId = mangaRepository.putSync(title);
  final chapters = _listedChapters(title.name ?? '', source, preview);
  for (final chapter in chapters) {
    chapter
      ..mangaId = mangaId
      ..manga.value = title;
  }
  chapterRepository.putAllSync(chapters);
  for (final chapter in chapters) {
    chapter.manga.saveSync();
  }
}

List<MChapter> episodesListed(
  String title,
  Source destinationSource,
  MManga preview,
) => [
  for (final c in preview.chapters ?? const <MChapter>[])
    if (destinationSource.itemType != ItemType.anime ||
        !ChapterRecognition.namesTrailer(
          title,
          c.name ?? '',
          c.scanlator ?? '',
        ))
      c,
];

List<Chapter> _listedChapters(
  String title,
  Source destinationSource,
  MManga preview,
) {
  final previewChapters = withoutRepeats(
    title,
    episodesListed(title, destinationSource, preview),
  );
  final now = DateTime.now().millisecondsSinceEpoch;
  final chapters = [
    for (final previewChapter in previewChapters)
      Chapter(
        name: previewChapter.name ?? '',
        url: previewChapter.url?.trim() ?? '',
        dateUpload: previewChapter.dateUpload ?? '',
        scanlator: previewChapter.scanlator ?? '',
        mangaId: null,
        updatedAt: now,
        isFiller: previewChapter.isFiller,
        thumbnailUrl: previewChapter.thumbnailUrl,
        description: previewChapter.description,
        downloadSize: previewChapter.downloadSize,
        duration: previewChapter.duration,
        number: previewChapter.number,
        isExtra: previewChapter.extra ?? false,
        locked: previewChapter.locked,
      ),
  ];
  return setPlaces(title, chapters) ? chapters : chapters.reversed.toList();
}

List<String> lossesInWords(
  AppLocalizations l10n,
  ItemType kind,
  LeftBehind lost,
) => [
  if (lost.read > 0)
    l10n.migrate_loses_read(countOfChapters(l10n, kind, lost.read)),
  if (lost.marks > 0)
    l10n.migrate_loses_marks(countOfChapters(l10n, kind, lost.marks)),
];

Manga? twinInLibrary(Manga title, Source source, String? link) =>
    mangaRepository
        .titlesAt(source, {?link, ?title.link})
        .firstWhereOrNull((t) => t.id != title.id && (t.favorite ?? false));

String becomesOneInWords(AppLocalizations l10n, ItemType kind, Manga other) =>
    (kind == ItemType.anime
    ? l10n.mass_migration_becomes_one_episodes
    : l10n.mass_migration_becomes_one)(
      other.name ?? l10n.mass_migration_unknown_title,
      isOwnFiles(other.source) ? l10n.own_files : other.source ?? l10n.unknown,
    );

LeftBehind leftBehind(Manga manga, Source destinationSource, MManga preview) {
  bool marked(Chapter c) =>
      (c.isBookmarked ?? false) ||
      decodeAnnotations(c.annotations).any((a) => !a.deleted);
  bool begun(Chapter c) =>
      (c.isRead ?? false) || (double.tryParse(c.lastPageRead ?? '') ?? 0) > 1;
  final olds = withoutTrailers(manga.chaptersInOrder());
  final last = olds.lastWhereOrNull(begun);
  if (last == null && !olds.any(marked)) {
    return nothingLeftBehind;
  }
  final title = preview.name.trimmedOrDefault(manga.name) ?? '';
  final news = _listedChapters(title, destinationSource, preview);
  for (final (i, chapter) in news.indexed) {
    chapter.id = -1 - i;
  }
  final found = chapterReplacements(
    manga.name ?? '',
    olds,
    title,
    news,
    video: manga.itemType == ItemType.anime,
  );
  final lost = olds.where((c) => found[c.id] == null).toList();
  final places = _placesIn(manga.name ?? '', olds);
  return (
    marks: lost.where(marked).length,
    read: lost.where(begun).map((c) => places[c.id] ?? c.name).toSet().length,
    place: last != null && found[last.id] == null,
  );
}

void _restoreMigrationProgress({
  required Manga oldManga,
  required _MigrationSnapshot snapshot,
}) {
  // Trailers are stored as watched, with the next episode's number
  final olds = withoutTrailers(snapshot.chaptersProgress);
  final replacementFor = chapterReplacements(
    snapshot.sourceTitle,
    olds,
    oldManga.name ?? '',
    chapterRepository.getAllByMangaId(oldManga.id),
    video: oldManga.itemType == ItemType.anime,
  );
  vocabularyRepository.followTitleSync(
    (source: snapshot.source, link: snapshot.link),
    oldManga,
    snapshot.chaptersProgress,
    replacementFor,
  );
  readingDayRepository.followTitleSync((
    name: snapshot.sourceTitle,
    source: snapshot.source,
    lang: snapshot.lang,
    link: snapshot.link,
  ), oldManga);
  final updatedChapters = <Chapter>[];
  for (final MapEntry(key: chapter, value: olds)
      in olds.groupListsBy((c) => replacementFor[c.id]).entries) {
    if (chapter == null) continue;
    mergeChapterProgress(chapter, olds);
    updatedChapters.add(chapter);
  }
  if (updatedChapters.isNotEmpty) {
    chapterRepository.putAllSync(updatedChapters);
    final copies = oldManga.copiesToMark(
      updatedChapters.where((c) => c.isRead ?? false),
      read: true,
    );
    chapterRepository.putAllSync([
      for (final copy in copies)
        copy
          ..isRead = true
          ..lastPageRead = '1'
          ..updatedAt = DateTime.now().millisecondsSinceEpoch,
    ]);
  }

  final historyChapter =
      replacementFor[snapshot.historyChapter?.id] ??
      updatedChapters.lastWhereOrNull((c) => c.isRead ?? false);
  if (snapshot.historyChapter != null && historyChapter != null) {
    historyRepository.putSync(
      History(
        mangaId: oldManga.id,
        date:
            snapshot.historyDate ??
            DateTime.now().millisecondsSinceEpoch.toString(),
        itemType: oldManga.itemType,
        chapterId: historyChapter.id,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        readingTimeSeconds: snapshot.readingSeconds,
        offContinue: snapshot.offContinue,
        offHistory: snapshot.offHistory,
        again: snapshot.again,
      )..chapter.value = historyChapter,
    );
  } else if (snapshot.readingSeconds > 0) {
    readingDayRepository.keepSync(oldManga, snapshot.readingSeconds);
  }
}

@visibleForTesting
Map<int?, Chapter> chapterReplacements(
  String oldTitle,
  List<Chapter> olds,
  String newTitle,
  List<Chapter> news, {
  bool video = false,
}) {
  String name(Chapter c) => ChapterRecognition.plainName(c.name ?? '');
  final from = Listing(
    oldTitle,
    olds,
    kind: video ? ItemType.anime : ItemType.manga,
  );
  final to = Listing(newTitle, news, kind: from.kind);
  var oldPlaces = _placesIn(oldTitle, olds);
  var newPlaces = _placesIn(newTitle, news);
  bool restarts(_Places places) => places.values.any((p) => p.season > 1);
  if (restarts(oldPlaces) != restarts(newPlaces)) {
    oldPlaces = _runningOn(oldPlaces);
    newPlaces = _runningOn(newPlaces);
  }
  final byPlace = news.groupListsBy((c) => newPlaces[c.id]);
  final byName = news.groupListsBy(name);
  return {
    for (final old in olds)
      if (from.isIssue(old))
        old.id: ?to.same(old, from).firstOrNull
      else if (switch (oldPlaces[old.id]) {
            null => null,
            final place => byPlace[place],
          }
          case final sameNumber?)
        old.id:
            sameNumber.firstWhereOrNull((c) => name(c) == name(old)) ??
            sameNumber.first
      else if (byName[name(old)] case [final sameName])
        old.id: sameName,
  };
}

typedef _Places = Map<int?, ({int season, double number})>;

_Places _placesIn(String title, List<Chapter> all) {
  final order = ChapterOrder(title, all);
  final recognition = ChapterRecognition();
  final places = <int?, ({int season, double number})>{};
  for (final chapter in all) {
    final key = order.numberOf(chapter);
    if (key == null) continue;
    final (season, number) = recognition.seasonAndNumberOf(title, chapter);
    places[chapter.id] = (
      season: key == number ? 1 : math.max(season, 1),
      number: number!,
    );
  }
  return places;
}

_Places _runningOn(_Places places) {
  final lengths = <int, int>{};
  for (final (:season, :number) in places.values) {
    lengths[season] = math.max(lengths[season] ?? 0, number.floor());
  }
  final before = <int, int>{};
  var count = 0;
  for (var season = 1; season <= lengths.length; season++) {
    if (!lengths.containsKey(season)) return places;
    before[season] = count;
    count += lengths[season]!;
  }
  return places.map(
    (id, place) =>
        MapEntry(id, (season: 1, number: place.number + before[place.season]!)),
  );
}
