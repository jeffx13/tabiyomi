import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/repositories/update_repository.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';
import 'package:mangayomi/services/local_books/local_sync.dart';
import 'package:mangayomi/models/device_local_settings.dart';
import 'package:mangayomi/services/sync/untold_removals.dart';
import 'package:mangayomi/services/title_choices.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';

// Covers edits made during the last sync, the host skips known rows
const _resendWindow = Duration(minutes: 10);

@visibleForTesting
int uploadFloor(int? uploadedFrom, int? hubSince, {required int now}) {
  final from = uploadedFrom ?? hubSince ?? 0;
  return uploadedFrom != null && uploadedFrom > now
      ? 0
      : max(0, from - _resendWindow.inMilliseconds);
}

typedef AheadRow = List<int>;

Map<String, AheadRow> datedAhead(
  Map<String, dynamic> response, {
  required int now,
}) => {
  for (final entity in [...syncEntities, 'settings'])
    for (final row
        in entity == 'settings'
            ? [?response[entity]]
            : response[entity] as List? ?? const [])
      if ((row as Map)['updatedAt'] case final int at when at > now)
        '$entity:${row['clientId']}': [at],
};

class ChangedRows {
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> manga;
  final List<Map<String, dynamic>> chapters;
  final List<Map<String, dynamic>> tracks;
  final List<Map<String, dynamic>> histories;
  final List<Map<String, dynamic>> updates;
  final List<Map<String, dynamic>> words;
  final List<Map<String, dynamic>> picks;
  final List<Map<String, dynamic>> readingDays;
  final Map<String, dynamic>? settings;

  final UntoldRemovals? removals;

  final List<UnsentSyncRow> unsent;

  ChangedRows._({
    required this.categories,
    required this.manga,
    required this.chapters,
    required this.tracks,
    required this.histories,
    required this.updates,
    required this.words,
    required this.picks,
    required this.readingDays,
    required this.settings,
    required this.removals,
    required this.unsent,
  });

  @visibleForTesting
  factory ChangedRows.fromRows({
    required List<Map<String, dynamic>> categories,
    required List<Map<String, dynamic>> manga,
    required List<Map<String, dynamic>> chapters,
    required List<Map<String, dynamic>> tracks,
    required List<Map<String, dynamic>> histories,
    required List<Map<String, dynamic>> updates,
    List<Map<String, dynamic>> words = const [],
    List<Map<String, dynamic>> picks = const [],
    List<Map<String, dynamic>> readingDays = const [],
    required Map<String, dynamic>? settings,
    UntoldRemovals? removals,
  }) {
    final unsent = <UnsentSyncRow>[];
    List<Map<String, dynamic>> fit(
      String entity,
      List<Map<String, dynamic>> rows,
    ) => [
      for (final row in rows)
        if (fitSyncRow(entity, row) case (row: final fitted?, tooLong: _))
          fitted
        else
          ?_noteUnsent(unsent, entity, row),
    ];
    return ChangedRows._(
      categories: fit('categories', categories),
      manga: fit('manga', manga),
      chapters: fit('chapters', chapters),
      tracks: fit('tracks', tracks),
      histories: fit('histories', histories),
      updates: fit('updates', updates),
      words: fit('words', words),
      picks: fit('picks', picks),
      readingDays: fit('readingDays', readingDays),
      settings: settings,
      removals: removals,
      unsent: unsent,
    );
  }

  factory ChangedRows.collect(SyncPreference prefs) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final since = uploadFloor(prefs.uploadedFrom, prefs.since, now: now);
    final chapters = chapterRepository.getChangedSince(since);
    final tracks = trackRepository.getChangedSince(since);
    final histories = historyRepository.getChangedSince(since);
    final updates = updateRepository.getChangedSince(since);
    final picks =
        TitleChoices.store?.changedSince(
          uploadFloor(prefs.picksSince, null, now: now),
        ) ??
        const {};
    // Send titles too, the host drops rows whose title it lacks
    final titles = {
      for (final m in mangaRepository.getChangedSince(since)) m.id: m,
    };
    final parents = {
      for (final c in chapters) ?c.mangaId,
      for (final t in tracks) ?t.mangaId,
      for (final h in histories) ?h.mangaId,
      for (final u in updates) ?u.mangaId,
      ...picks.keys,
    }.difference(titles.keys.toSet());
    final settings = settingsRepository.current;
    return ChangedRows._of(
      categories: categoryRepository.getChangedSince(since),
      manga: [
        ...titles.values,
        ...mangaRepository.getAllByIds([...parents]).nonNulls,
      ],
      chapters: chapters,
      tracks: tracks,
      histories: histories,
      updates: updates,
      words: vocabularyRepository.getChangedSince(
        uploadFloor(prefs.wordsSince, null, now: now),
      ),
      picks: picks,
      readingDays: readingDayRepository.getChangedSince(
        uploadFloor(prefs.daysSince, null, now: now),
      ),
      // An empty library is a new device, its default settings must not win
      settings:
          (settings.updatedAt ?? 0) >= since &&
              mangaRepository.countFavorites() > 0
          ? settings
          : null,
      removals: UntoldRemovals.read(),
    ).._dateAfter(prefs.aheadRows);
  }

  final dated = <String, AheadRow>{};

  /// Date it after the held one, or the host takes it for older
  void _dateAfter(String? held) {
    if (held == null) return;
    final dates = jsonDecode(held) as Map<String, dynamic>;
    for (final (entity, rows) in [
      ..._byEntity,
      ('settings', [?settings]),
    ]) {
      for (final row in rows) {
        final key = '$entity:${row['clientId']}';
        final other = (dates[key] as List?)?.cast<int>();
        final own = row['updatedAt'] as int;
        if (other == null || own >= other.first) continue;
        final at = other.length > 1 && other[1] == own
            ? other.first
            : other.first + 1;
        dated[key] = [at, own];
        row['updatedAt'] = at;
        if (row['data'] case final Map data when entity == 'settings') {
          data['updatedAt'] = at;
        }
      }
    }
  }

  List<(String, List<Map<String, dynamic>>)> get _byEntity => [
    ('categories', categories),
    ('manga', manga),
    ('chapters', chapters),
    ('tracks', tracks),
    ('updates', updates),
    ('histories', histories),
    ('words', words),
    ('picks', picks),
    ('readingDays', readingDays),
  ];

  factory ChangedRows.collectAll({required int from, String? ahead}) =>
      ChangedRows._of(
        categories: categoryRepository.getAll(),
        manga: mangaRepository.getAll(),
        chapters: chapterRepository.getAll(),
        tracks: trackRepository.getAll(),
        histories: historyRepository.getAll(),
        updates: updateRepository.getAll(),
        words: vocabularyRepository.getAll(),
        picks: TitleChoices.store?.changedSince(0) ?? const {},
        readingDays: readingDayRepository.getAll(),
        settings: settingsRepository.current,
        from: from,
      ).._dateAfter(ahead);

  factory ChangedRows._of({
    required List<Category> categories,
    required List<Manga> manga,
    required List<Chapter> chapters,
    required List<Track> tracks,
    required List<History> histories,
    required List<Update> updates,
    required List<VocabularyWord> words,
    required Map<int, TitleChoice> picks,
    required List<ReadingDay> readingDays,
    required Settings? settings,
    UntoldRemovals? removals,
    int? from,
  }) {
    final outside = _localTitlesOutsideLibrary();
    final keys = localKeys(mangaRepository.getLocalArchive());
    return ChangedRows.fromRows(
      categories: [for (final c in categories) _categoryToWire(c, from: from)],
      manga: [
        for (final m in manga)
          if (_sendsTitle(m)) ?_mangaToWire(m, keys, from: from),
      ],
      chapters: [
        for (final c in chapters)
          if (!outside.contains(c.mangaId)) ?_chapterToWire(c, from: from),
      ],
      tracks: [
        for (final t in tracks)
          if (!outside.contains(t.mangaId)) ?_trackToWire(t, from: from),
      ],
      histories: [
        for (final h in histories)
          if (!outside.contains(h.mangaId)) ?_historyToWire(h, from: from),
      ],
      updates: [
        for (final u in updates)
          if (!outside.contains(u.mangaId)) ?_updateToWire(u, from: from),
      ],
      words: [for (final w in words) ?_wordToWire(w, from: from)],
      picks: [
        for (final MapEntry(:key, :value) in picks.entries)
          if (!outside.contains(key)) ?_picksToWire(key, value, from: from),
      ],
      readingDays: [for (final d in readingDays) ?_dayToWire(d, from: from)],
      settings: settings == null ? null : _settingsToWire(settings, from: from),
      removals: removals,
    );
  }

  /// Server refuses bodies over 25 MiB and drops rows sent before their parent
  List<Map<String, dynamic>> chunked(int maxRows, {int maxBytes = 8 << 20}) {
    final encoder = JsonUtf8Encoder();
    var chunk = <String, dynamic>{'settings': ?settings};
    var bytes = settings == null ? 0 : encoder.convert(settings).length;
    final chunks = [chunk];
    for (final (key, rows) in _byEntity) {
      for (final row in rows) {
        final size = encoder.convert(row).length;
        final full = (chunk[key] as List?)?.length == maxRows;
        if (full || chunk.isNotEmpty && bytes + size > maxBytes) {
          chunks.add(chunk = {});
          bytes = 0;
        }
        ((chunk[key] ??= <Map<String, dynamic>>[]) as List).add(row);
        bytes += size;
      }
    }
    return chunks;
  }
}

class UnsentSyncRow {
  const UnsentSyncRow(this.entity, this.name, this.field);

  final String entity;

  final String? name;

  final String field;

  @override
  String toString() {
    final name = this.name;
    return name == null || name.isEmpty ? '$entity.$field' : '"$name" ($field)';
  }
}

Map<String, dynamic>? _noteUnsent(
  List<UnsentSyncRow> unsent,
  String entity,
  Map<String, dynamic> row,
) {
  final name = row['name'] ?? row['title'] ?? row['chapterName'];
  unsent.add(
    UnsentSyncRow(
      entity,
      name is String ? name : null,
      fitSyncRow(entity, row).tooLong!,
    ),
  );
  return null;
}

bool _sendsTitle(Manga m) => sendsTitle(
  isLocal: m.isLocalArchive == true,
  favorite: m.favorite == true,
  updatedAt: m.updatedAt ?? 0,
);

Set<int?> _localTitlesOutsideLibrary() => {
  for (final m in mangaRepository.getLocalArchive())
    if (!sendsTitleRows(isLocal: true, favorite: m.favorite == true)) m.id,
};

int _dated(int? own, int? from) => max(own ?? 0, from ?? 0);

Map<String, dynamic>? _wordToWire(VocabularyWord w, {int? from}) =>
    (w.clientId ?? 0) <= 0
    ? null
    : {
        'clientId': w.clientId,
        'word': w.word,
        'base': w.base,
        'lang': w.lang,
        'reading': w.reading,
        'meaning': w.meaning,
        'dictionary': w.dictionary,
        'note': w.note,
        'sentence': w.sentence,
        'bookTitle': w.bookTitle,
        'source': w.source,
        'link': w.link,
        'chapterUrl': w.chapterUrl,
        'archivePath': ?w.archivePath,
        'cfi': w.cfi,
        'createdAt': w.createdAt,
        ...w.progress,
        'updatedAt': _dated(w.updatedAt, from),
      };

Map<String, dynamic>? _picksToWire(
  int mangaId,
  TitleChoice picks, {
  int? from,
}) {
  final title = mangaRepository.findById(mangaId);
  final clientId = title?.clientId;
  if (title == null || clientId == null || !_sendsTitle(title)) return null;
  return {
    'clientId': clientId,
    'mangaClientId': clientId,
    'data': picks.data,
    'updatedAt': _dated(picks.at, from),
  };
}

Map<String, dynamic>? _dayToWire(ReadingDay d, {int? from}) =>
    (d.clientId ?? 0) <= 0
    ? null
    : {
        ...d.toJson(),
        'itemType': wireItemTypes[d.itemType.index],
        'updatedAt': _dated(d.updatedAt, from),
      };

Map<String, dynamic> _categoryToWire(Category c, {int? from}) => {
  'clientId': c.clientId,
  'name': c.name,
  'forItemType': wireItemTypes[c.forItemType.index],
  'pos': c.pos,
  'hide': c.hide ?? false,
  'shouldUpdate': c.shouldUpdate ?? true,
  'updatedAt': _dated(c.updatedAt, from),
};

Map<String, dynamic>? _mangaToWire(
  Manga m,
  Map<int, String> localKeys, {
  int? from,
}) {
  if (m.clientId == null) return null;
  return {
    'clientId': m.clientId,
    'source': m.source,
    'link': m.link,
    if (isLocalTitle(m)) 'localKey': localKeys[m.id] ?? '',
    'itemType': wireItemTypes[m.itemType.index],
    'name': m.name,
    'imageUrl': m.imageUrl,
    'description': m.description,
    'author': m.author,
    'artist': m.artist,
    'status': wireStatuses[m.status.index],
    'genre': m.genre ?? [],
    'lang': m.lang,
    'lastUpdate': m.lastUpdate,
    'favorite': m.favorite ?? false,
    'dateAdded': m.dateAdded,
    'lastRead': m.lastRead,
    'isLocalArchive': m.isLocalArchive ?? false,
    'customCoverFromTracker': m.customCoverFromTracker,
    'releasePlan': m.releasePlan,
    'trackerIds': m.trackerIds,
    'seasons': m.seasons,
    'categoryClientIds': (m.categories ?? [])
        .map((id) => categoryRepository.findById(id)?.clientId)
        .nonNulls
        .toList(),
    'updatedAt': _dated(m.updatedAt, from),
  };
}

Map<String, dynamic>? _chapterToWire(Chapter c, {int? from}) {
  final mangaClientId = c.mangaId == null
      ? null
      : mangaRepository.findById(c.mangaId!)?.clientId;
  if (c.clientId == null || mangaClientId == null) return null;
  return {
    'clientId': c.clientId,
    'mangaClientId': mangaClientId,
    'name': c.name,
    'url': c.url,
    'scanlator': c.scanlator,
    'dateUpload': int.tryParse(c.dateUpload ?? ''),
    'isFiller': c.isFiller ?? false,
    'thumbnailUrl': c.thumbnailUrl,
    'description': c.description,
    'downloadSize': int.tryParse(c.downloadSize ?? ''),
    'duration': int.tryParse(c.duration ?? ''),
    'isRead': c.isRead ?? false,
    'isBookmarked': c.isBookmarked ?? false,
    'lastPageRead':
        from != null &&
            from >= (c.updatedAt ?? 0) &&
            (c.lastPageRead ?? '').isEmpty
        ? '1'
        : c.lastPageRead,
    'position': c.position,
    'annotations': c.annotations,
    'number': c.number,
    'isExtra': c.isExtra ?? false,
    if ((c.archivePath ?? '').isNotEmpty) 'archivePath': c.archivePath,
    'updatedAt': _dated(c.updatedAt, from),
  };
}

Map<String, dynamic>? _trackToWire(Track t, {int? from}) {
  final mangaClientId = t.mangaId == null
      ? null
      : mangaRepository.findById(t.mangaId!)?.clientId;
  if (t.clientId == null || mangaClientId == null) return null;
  return {
    'clientId': t.clientId,
    'mangaClientId': mangaClientId,
    'syncId': t.syncId,
    'mediaId': t.mediaId,
    'libraryId': t.libraryId,
    'title': t.title,
    'lastChapterRead': t.lastChapterRead,
    'totalChapter': t.totalChapter,
    'score': t.score,
    'status': wireTrackStatuses[t.status.index],
    'startedReadingDate': t.startedReadingDate,
    'finishedReadingDate': t.finishedReadingDate,
    'trackingUrl': t.trackingUrl,
    'unlisted': t.unlisted,
    'season': t.season,
    'itemType': wireItemTypes[t.itemType.index],
    'updatedAt': _dated(t.updatedAt, from),
  };
}

Map<String, dynamic>? _historyToWire(History h, {int? from}) {
  final mangaClientId = h.mangaId == null
      ? null
      : mangaRepository.findById(h.mangaId!)?.clientId;
  final chapterClientId = h.chapterId == null
      ? null
      : chapterRepository.findByIdSync(h.chapterId!)?.clientId;
  if (h.clientId == null || mangaClientId == null || chapterClientId == null) {
    return null;
  }
  return {
    'clientId': h.clientId,
    'mangaClientId': mangaClientId,
    'chapterClientId': chapterClientId,
    'itemType': wireItemTypes[h.itemType.index],
    'date': int.tryParse(h.date ?? ''),
    'readingTimeSeconds': h.readingTimeSeconds ?? 0,
    'offContinue': h.offContinue ?? false,
    'offHistory': h.offHistory ?? false,
    'again': h.again ?? false,
    'updatedAt': _dated(h.updatedAt, from),
  };
}

Map<String, dynamic>? _updateToWire(Update u, {int? from}) {
  final mangaClientId = u.mangaId == null
      ? null
      : mangaRepository.findById(u.mangaId!)?.clientId;
  if (u.clientId == null || mangaClientId == null) return null;
  return {
    'clientId': u.clientId,
    'mangaClientId': mangaClientId,
    'chapterName': u.chapterName,
    'date': int.tryParse(u.date ?? ''),
    'updatedAt': _dated(u.updatedAt, from),
  };
}

Map<String, dynamic> _settingsToWire(Settings settings, {int? from}) {
  final json = settingsToSend(settings);
  json['updatedAt'] = _dated(json['updatedAt'] as int?, from);
  return {'data': json, 'updatedAt': json['updatedAt']};
}
