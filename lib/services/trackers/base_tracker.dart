import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_search.dart';

abstract class BaseTracker {
  Future<bool> checkRefresh();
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

  (int, int) getScoreValue();

  String displayScore(int score);
}
