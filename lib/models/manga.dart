import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/listed_season.dart';
import 'package:mangayomi/models/release_plan.dart';
import 'package:mangayomi/models/tracker_ids.dart';
part 'manga.g.dart';

const openedVideoSource = 'opened-video';

@collection
@Name("Manga")
class Manga {
  Id? id;

  @Index()
  int? clientId;

  String? name;

  String? link;

  String? imageUrl;

  String? description;

  String? author;

  String? artist;

  @enumerated
  late Status status;

  @Index()
  @enumerated
  late ItemType itemType;

  List<String>? genre;

  @Index(composite: [CompositeIndex('itemType')])
  bool? favorite;

  @Index(type: IndexType.hash)
  String? source;

  String? lang;

  int? dateAdded;

  int? lastUpdate;

  int? lastRead;

  List<int>? categories;

  bool? isLocalArchive;

  List<byte>? customCoverImage;

  String? customCoverFromTracker;

  String? coverStamp;

  int? nextUpdate;

  String? releasePlan;

  String? trackerIds;

  String? seasons;

  int? standsFor;

  @Index()
  int? updatedAt;

  int? sourceId;

  @Backlink(to: "manga")
  final chapters = IsarLinks<Chapter>();

  Manga({
    this.id = Isar.autoIncrement,
    this.clientId,
    required this.source,
    required this.author,
    required this.artist,
    this.favorite = false,
    required this.genre,
    required this.imageUrl,
    required this.lang,
    required this.link,
    required this.name,
    required this.status,
    required this.description,
    required this.sourceId,
    this.itemType = ItemType.manga,
    this.dateAdded,
    this.lastUpdate,
    this.categories,
    this.lastRead = 0,
    this.isLocalArchive = false,
    this.customCoverImage,
    this.customCoverFromTracker,
    this.coverStamp,
    this.nextUpdate,
    this.releasePlan,
    this.trackerIds,
    this.seasons,
    this.standsFor,
    this.updatedAt = 0,
  });

  Manga.fromJson(Map<String, dynamic> json) {
    author = json['author'];
    artist = json['artist'];
    categories = json['categories']?.cast<int>();
    clientId = json['clientId'];
    customCoverImage = json['customCoverImage']?.cast<int>();
    dateAdded = json['dateAdded'];
    description = json['description'];
    favorite = json['favorite'] ?? false;
    genre = json['genre']?.cast<String>() ?? [];
    id = json['id'];
    imageUrl = json['imageUrl'];
    isLocalArchive = json['isLocalArchive'] ?? false;
    itemType = ItemType.values[json['itemType'] ?? 0];
    lang = json['lang'];
    lastRead = json['lastRead'] ?? 0;
    lastUpdate = json['lastUpdate'];
    link = json['link'];
    name = json['name'];
    source = json['source'];
    status = Status.values[json['status']];
    customCoverFromTracker = json['customCoverFromTracker'];
    coverStamp = json['coverStamp'];
    nextUpdate = json['nextUpdate'];
    releasePlan = json['releasePlan'];
    trackerIds = json['trackerIds'];
    seasons = json['seasons'];
    standsFor = json['standsFor'];
    updatedAt = json['updatedAt'] ?? 0;
    sourceId = json['sourceId'];
  }

  Map<String, dynamic> toJson() => {
    'author': author,
    'artist': artist,
    'categories': categories,
    'clientId': clientId,
    'customCoverImage': customCoverImage,
    'dateAdded': dateAdded,
    'description': description,
    'favorite': favorite,
    'genre': genre,
    'id': id,
    'imageUrl': imageUrl,
    'isLocalArchive': isLocalArchive,
    'itemType': itemType.index,
    'lang': lang,
    'lastRead': lastRead,
    'lastUpdate': lastUpdate,
    'link': link,
    'name': name,
    'source': source,
    'status': status.index,
    'customCoverFromTracker': customCoverFromTracker,
    'coverStamp': coverStamp,
    'nextUpdate': nextUpdate,
    'releasePlan': releasePlan,
    'trackerIds': trackerIds,
    'seasons': seasons,
    'standsFor': standsFor,
    'updatedAt': updatedAt ?? 0,
    'sourceId': sourceId,
  };
}

extension ImportedManga on Manga {
  bool get isImported => (isLocalArchive ?? false) && source != 'local';
}

extension MangaCover on Manga {
  String get coverUrl => customCoverFromTracker ?? imageUrl ?? '';

  bool get hasOwnCover =>
      customCoverImage != null || customCoverFromTracker != null;
}

extension StoredAsText on Manga {
  ReleasePlan? get ownReleases => ReleasePlan.decode(releasePlan);

  bool get getsNothingMore => ownReleases?.days.isEmpty ?? false;

  Map<int, int> get idsOnTrackers => decodeTrackerIds(trackerIds);

  List<ListedSeason> get listedSeasons => ListedSeason.decode(seasons);
}

enum Status {
  ongoing,
  completed,
  canceled,
  unknown,
  onHiatus,
  publishingFinished,
}

Status convertStatusFromTachiBk(int idx) {
  switch (idx) {
    case 1:
      return Status.ongoing;
    case 2:
      return Status.completed;
    case 4:
      return Status.publishingFinished;
    case 5:
      return Status.canceled;
    case 6:
      return Status.onHiatus;
    default:
      return Status.unknown;
  }
}

enum ItemType { manga, anime, novel }
