import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'base_tracker.dart';
part 'local_tracker.g.dart';

@riverpod
class LocalTracker extends _$LocalTracker implements BaseTracker {
  @override
  void build({
    required int syncId,
    required ItemType? itemType,
    required dynamic widgetRef,
  }) {}

  Tracks get _tracks => widgetRef.read(tracksProvider(syncId: syncId).notifier);

  void enable() => _tracks.login(TrackPreference(syncId: syncId));

  void disable() => _tracks.logout();

  @override
  Future<bool> checkRefresh() async => true;

  @override
  Future<Track?> findLibItem(Track track, bool isManga) async =>
      _withSeriesLength(track);

  @override
  Future<Track> update(
    Track track,
    bool isManga, {
    Track? before,
    bool rated = false,
  }) async => _withSeriesLength(
    stampLocalTrackDates(track, DateTime.now().millisecondsSinceEpoch),
  );

  Track _withSeriesLength(Track track) {
    final manga = track.mangaId == null
        ? null
        : mangaRepository.findById(track.mangaId!);
    if (manga != null) {
      track.totalChapter = localSeriesLength(
        manga.status,
        manga.chapters.countSync(),
      );
    }
    return track;
  }

  @override
  Future<void> remove(Track track, bool isManga) async {}

  @override
  List<TrackStatus> statusList(bool isManga) =>
      localTrackStatuses(itemType != ItemType.anime);

  @override
  Future<List<TrackSearch>> search(String query, bool isManga) async {
    final needle = query.trim().toLowerCase();
    return [
      for (final track in _held())
        if ((track.title ?? '').toLowerCase().contains(needle))
          localTrackSearch(track, _cover(track)),
    ];
  }

  @override
  Future<List<TrackSearch>> fetchGeneralData({
    bool isManga = true,
    String rankingType = '',
  }) async => const [];

  @override
  Future<List<TrackSearch>> fetchUserData({bool isManga = true}) async => [
    for (final track in _held()) localTrackSearch(track, _cover(track)),
  ];

  List<TrackSearch> byStatus(TrackStatus status) => [
    for (final track in _held())
      if (track.status == status) localTrackSearch(track, _cover(track)),
  ];

  List<Track> _held() =>
      trackRepository.getBySyncIdAndItemType(syncId, itemType ?? ItemType.manga)
        ..sort((a, b) => (b.updatedAt ?? 0).compareTo(a.updatedAt ?? 0));

  String? _cover(Track track) {
    final manga = track.mangaId == null
        ? null
        : mangaRepository.findById(track.mangaId!);
    return manga?.customCoverFromTracker ?? manga?.imageUrl;
  }

  @override
  (int, int) getScoreValue() => (10, 1);

  @override
  String displayScore(int score) => '$score';
}

List<TrackStatus> localTrackStatuses(bool isManga) => [
  isManga ? TrackStatus.reading : TrackStatus.watching,
  TrackStatus.completed,
  TrackStatus.onHold,
  TrackStatus.dropped,
  isManga ? TrackStatus.planToRead : TrackStatus.planToWatch,
  isManga ? TrackStatus.reReading : TrackStatus.reWatching,
];

int localSeriesLength(Status status, int chapterCount) =>
    status == Status.completed || status == Status.publishingFinished
    ? chapterCount
    : 0;

Track stampLocalTrackDates(Track track, int now) {
  if ((track.startedReadingDate ?? 0) <= 0 &&
      ((track.lastChapterRead ?? 0) > 0 ||
          track.status == TrackStatus.completed)) {
    track.startedReadingDate = now;
  }
  if ((track.finishedReadingDate ?? 0) <= 0 &&
      track.status == TrackStatus.completed) {
    track.finishedReadingDate = now;
  }
  return track;
}

Track newLocalTrack(Manga manga, int chapterCount) {
  final isManga = manga.itemType != ItemType.anime;
  return Track(
    mangaId: manga.id,
    mediaId: manga.id,
    syncId: TrackerProviders.local.syncId,
    title: manga.name,
    score: 0,
    lastChapterRead: 0,
    totalChapter: localSeriesLength(manga.status, chapterCount),
    status: isManga ? TrackStatus.planToRead : TrackStatus.planToWatch,
    startedReadingDate: 0,
    finishedReadingDate: 0,
    itemType: manga.itemType,
  );
}

TrackSearch localTrackSearch(Track track, String? coverUrl) => TrackSearch(
  mediaId: track.mangaId,
  syncId: track.syncId,
  title: track.title,
  lastChapterRead: track.lastChapterRead,
  totalChapter: track.totalChapter,
  score: (track.score ?? 0) > 0 ? track.score!.toDouble() : null,
  status: track.status.name,
  startedReadingDate: track.startedReadingDate,
  finishedReadingDate: track.finishedReadingDate,
  trackingUrl: '',
  coverUrl: coverUrl ?? '',
);
