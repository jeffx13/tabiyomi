import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/book_annotation.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/manga.dart';
part 'chapter.g.dart';

@collection
@Name("Chapter")
class Chapter {
  Id? id;

  @Index()
  int? clientId;

  @Index(composite: [CompositeIndex('isRead')])
  int? mangaId;

  String? name;

  String? url;

  String? dateUpload;

  String? scanlator;

  @Index()
  bool? isBookmarked;

  @Index()
  bool? isRead;

  String? lastPageRead;

  int? pageCount;

  double? pageSpot;
  int? pageSpotAt;
  double? spotToResume() => pageSpotAt == updatedAt ? pageSpot : null;

  void touch(int now) {
    if (pageSpotAt == updatedAt) pageSpotAt = now;
    updatedAt = now;
  }

  String? archivePath;

  String? fileStamp;

  bool? isFiller;

  String? thumbnailUrl;

  String? description;

  String? downloadSize;

  String? duration;

  @Index()
  int? updatedAt;

  double? number;

  bool? isExtra;

  bool? isTrailer;

  @Enumerated(EnumType.name)
  ChapterLock? locked;

  int? place;

  int? unlistedSince;

  /// Only set after a day, a broken site may list fewer chapters
  bool? isUnlisted;

  int? depth;

  String? position;

  String? annotations;

  final manga = IsarLink<Manga>();

  Chapter({
    this.id = Isar.autoIncrement,
    this.clientId,
    required this.mangaId,
    required this.name,
    this.url = '',
    this.dateUpload = '',
    this.isBookmarked = false,
    this.scanlator = '',
    this.isRead = false,
    this.lastPageRead = '',
    this.pageCount,
    this.archivePath = '',
    this.fileStamp,
    this.isFiller = false,
    this.thumbnailUrl,
    this.description,
    this.downloadSize,
    this.duration,
    this.updatedAt = 0,
    this.number,
    this.isExtra = false,
    this.isTrailer = false,
    this.locked,
  });

  @ignore
  bool get hasBookmark =>
      (isBookmarked ?? false) ||
      (annotations?.contains('bookmark') ?? false) &&
          decodeAnnotations(annotations).any((a) => a.isBookmark && !a.deleted);

  /// "1" marks it as changed, or sync brings the bookmark back
  void setBookmarked(bool value) {
    isBookmarked = value;
    if (!value && (lastPageRead ?? '').isEmpty) lastPageRead = '1';
  }

  Chapter.fromJson(Map<String, dynamic> json) {
    archivePath = json['archivePath'] ?? '';
    clientId = json['clientId'];
    dateUpload = json['dateUpload'] ?? '';
    id = json['id'];
    isBookmarked = json['isBookmarked'] ?? false;
    isRead = json['isRead'] ?? false;
    lastPageRead = json['lastPageRead'] ?? '';
    pageCount = json['pageCount'];
    mangaId = json['mangaId'];
    name = json['name'];
    scanlator = json['scanlator'] ?? '';
    url = json['url'] ?? '';
    isFiller = json['isFiller'] ?? false;
    thumbnailUrl = json['thumbnailUrl'];
    description = json['description'];
    downloadSize = json['downloadSize'];
    duration = json['duration'];
    updatedAt = json['updatedAt'] ?? 0;
    number = (json['number'] as num?)?.toDouble();
    isExtra = json['isExtra'] ?? false;
    isTrailer = json['isTrailer'] ?? false;
    locked = ChapterLock.of(json['locked']);
    place = json['place'];
    unlistedSince = json['unlistedSince'];
    isUnlisted = json['isUnlisted'];
    depth = json['depth'];
    position = json['position'];
    annotations = json['annotations'];
  }

  Map<String, dynamic> toJson() => {
    'archivePath': archivePath,
    'clientId': clientId,
    'dateUpload': dateUpload,
    'id': id,
    'isBookmarked': isBookmarked,
    'isRead': isRead,
    'lastPageRead': lastPageRead,
    'pageCount': pageCount,
    'mangaId': mangaId,
    'name': name,
    'scanlator': scanlator,
    'url': url,
    'isFiller': isFiller,
    'thumbnailUrl': thumbnailUrl,
    'description': description,
    'downloadSize': downloadSize,
    'duration': duration,
    'updatedAt': updatedAt ?? 0,
    'number': number,
    'isExtra': isExtra ?? false,
    'isTrailer': isTrailer ?? false,
    'locked': locked?.name,
    'place': place,
    'unlistedSince': unlistedSince,
    'isUnlisted': isUnlisted,
    'depth': depth,
    'position': position,
    'annotations': annotations,
  };
}
