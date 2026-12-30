import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/manga.dart';
part 'track.g.dart';

@collection
@Name("Track")
class Track {
  Id? id;

  @Index()
  int? clientId;

  int? libraryId;

  int? mediaId;

  @Index(composite: [CompositeIndex('itemType')])
  int? mangaId;

  @Index()
  int? syncId;

  String? title;

  int? lastChapterRead;

  int? totalChapter;

  int? volumes;

  int? totalVolumes;

  int? score;

  @enumerated
  late TrackStatus status;

  int? startedReadingDate;

  int? finishedReadingDate;

  String? trackingUrl;

  @enumerated
  late ItemType itemType;

  @Index()
  int? updatedAt;

  bool? pendingSync;

  bool? unlisted;

  @enumerated
  List<TrackField>? changedByHand;

  int? declinedAt;

  int? season;

  @ignore
  bool get onList => unlisted != true || (pendingSync ?? false);

  Track({
    this.id = Isar.autoIncrement,
    this.clientId,
    this.libraryId,
    this.mediaId,
    this.mangaId,
    this.syncId,
    this.title,
    this.lastChapterRead,
    this.totalChapter,
    this.volumes,
    this.totalVolumes,
    this.score,
    required this.status,
    this.startedReadingDate,
    this.finishedReadingDate,
    this.trackingUrl,
    this.itemType = ItemType.manga,
    this.updatedAt = 0,
    this.unlisted,
    this.season,
  });
  Track.fromJson(Map<String, dynamic> json) {
    clientId = json['clientId'];
    finishedReadingDate = json['finishedReadingDate'];
    id = json['id'];
    lastChapterRead = json['lastChapterRead'];
    libraryId = json['libraryId'];
    mangaId = json['mangaId'];
    mediaId = json['mediaId'];
    score = json['score'];
    startedReadingDate = json['startedReadingDate'];
    status = TrackStatus.values[json['status']];
    syncId = json['syncId'];
    title = json['title'];
    totalChapter = json['totalChapter'];
    volumes = json['volumes'];
    totalVolumes = json['totalVolumes'];
    trackingUrl = json['trackingUrl'];
    final isManga = json['isManga'];
    if (json['itemType'] != null || isManga != null) {
      itemType = ItemType.values[json['itemType'] ?? (isManga! ? 0 : 1)];
    }
    updatedAt = json['updatedAt'] ?? 0;
    unlisted = json['unlisted'];
    season = json['season'];
    pendingSync = json['pendingSync'];
    declinedAt = json['declinedAt'];
    changedByHand = [
      for (final field in json['changedByHand'] as List? ?? const [])
        TrackField.values[field],
    ];
    if (changedByHand!.isEmpty) changedByHand = null;
  }

  Track copy() => Track.fromJson(toJsonHere());

  Map<String, dynamic> toJsonHere() => {
    ...toJson(),
    'pendingSync': pendingSync,
    'declinedAt': declinedAt,
    'changedByHand': [
      for (final field in changedByHand ?? const []) field.index,
    ],
  };

  void keepUnsent(Iterable<Track> here) {
    for (final now in here) {
      if (now.syncId != syncId ||
          now.mediaId != mediaId ||
          now.itemType != itemType ||
          (now.updatedAt ?? 0) <= (updatedAt ?? 0)) {
        continue;
      }
      if (!(now.pendingSync ?? false)) pendingSync = false;
      final left = changedByHand?.where(
        (field) => now.changedByHand?.contains(field) ?? false,
      );
      changedByHand = left == null || left.isEmpty ? null : left.toList();
    }
  }

  int valueOf(TrackField field) => switch (field) {
    TrackField.status => status.index,
    TrackField.progress => lastChapterRead ?? 0,
    TrackField.score => score ?? 0,
    TrackField.started => startedReadingDate ?? 0,
    TrackField.finished => finishedReadingDate ?? 0,
    TrackField.volumes => volumes ?? 0,
  };

  Set<TrackField> differencesTo(Track other) => {
    for (final field in TrackField.values)
      if (valueOf(field) != other.valueOf(field)) field,
  };

  Map<String, dynamic> toJson() => {
    'clientId': clientId,
    'finishedReadingDate': finishedReadingDate,
    'id': id,
    'lastChapterRead': lastChapterRead,
    'libraryId': libraryId,
    'mangaId': mangaId,
    'mediaId': mediaId,
    'score': score,
    'startedReadingDate': startedReadingDate,
    'status': status.index,
    'syncId': syncId,
    'title': title,
    'totalChapter': totalChapter,
    'volumes': volumes,
    'totalVolumes': totalVolumes,
    'trackingUrl': trackingUrl,
    'itemType': itemType.index,
    'updatedAt': updatedAt ?? 0,
    'unlisted': unlisted,
    'season': season,
  };
}

enum TrackField { status, progress, score, started, finished, volumes }

enum TrackStatus {
  reading,
  completed,
  onHold,
  dropped,
  planToRead,
  reReading,
  watching,
  planToWatch,
  reWatching,
}

enum TrackerProviders {
  myAnimeList(1),
  anilist(2),
  kitsu(3),
  simkl(4),
  trakt(5),

  local(6),
  bangumi(7);

  const TrackerProviders(this.syncId);

  final int syncId;

  static TrackerProviders? of(int? syncId) {
    for (final tracker in values) {
      if (tracker.syncId == syncId) return tracker;
    }
    return null;
  }

  bool knows(ItemType itemType) =>
      itemType == ItemType.anime || this != simkl && this != trakt;

  /// Bangumi's API can't remove list entries or set dates
  bool get canRemove => this != bangumi;
  bool get hasDates => this != bangumi;
}
