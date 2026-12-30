import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/services/trackers/tracker_sign_in.dart';

abstract class BaseTracker {
  BaseTracker(this.signIn, [this.itemType]);

  final TrackerSignIn signIn;
  final ItemType? itemType;

  int get syncId => signIn.syncId;
  TrackPreference? get account => signIn.account;

  bool get isManga => itemType != null && itemType != ItemType.anime;

  Future<bool> checkRefresh() async => true;

  Future<Track?> findLibItem(Track track, bool isManga);

  Future<Track> update(
    Track track,
    bool isManga, {
    Track? before,
    bool rated = false,
  });

  Future<void> remove(Track track, bool isManga);
  List<TrackStatus> statusList(bool isManga);
  Future<List<TrackSearch>> search(String query, bool isManga);

  Future<List<TrackSearch>> ranked(String by, bool isManga);

  Future<List<TrackSearch>> listed(TrackStatus status, bool isManga);

  Future<String?> coverOf(TrackSearch entry) async => null;

  List<TrackStatus> get statuses {
    final known = statusList(isManga);
    return [
      for (final status in TrackStatus.values)
        if (known.contains(status)) status,
    ];
  }

  (int, int) getScoreValue() => (10, 1);

  String displayScore(int score) => '$score';
}
