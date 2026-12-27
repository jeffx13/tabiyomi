import 'package:isar_community/isar.dart';
part 'track_search.g.dart';

@embedded
class TrackSearch {
  int? id;

  int? libraryId;

  int? mediaId;

  int? syncId;

  String? title;

  int? lastChapterRead;

  int? totalChapter;

  double? score;

  String? status;

  int? startedReadingDate;

  int? finishedReadingDate;

  String? trackingUrl;

  String? coverUrl;

  String? summary;

  String? publishingStatus;

  String? publishingType;

  String? startDate;

  List<String>? genres;

  int? malId;

  String? format;

  String? originalTitle;

  int? aired;

  @ignore
  List<String> names = const [];

  TrackSearch({
    this.id,
    this.libraryId,
    this.mediaId,
    this.syncId,
    this.title,
    this.lastChapterRead,
    this.totalChapter,
    this.score,
    this.status = '',
    this.startedReadingDate,
    this.finishedReadingDate,
    this.trackingUrl,
    this.coverUrl = '',
    this.publishingStatus = '',
    this.publishingType = '',
    this.startDate = '',
    this.summary = '',
    this.genres,
    this.malId,
    this.format,
    this.originalTitle,
    this.aired,
    this.names = const [],
  });
}

extension TrackSearchScore on TrackSearch {
  String? get scoreLabel {
    final s = score;
    return s == null || s <= 0 ? null : s.toStringAsFixed(1);
  }

  bool? get isOver => switch ((publishingStatus ?? '').toLowerCase()) {
    '' => aired != null ? false : null,
    'finished' ||
    'finished airing' ||
    'ended' ||
    'cancelled' ||
    'canceled' ||
    'discontinued' => true,
    _ => false,
  };
}
