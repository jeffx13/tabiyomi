import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/services/trackers/anilist.dart';
import 'package:mangayomi/services/trackers/bangumi_tracker.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';
import 'package:mangayomi/services/trackers/kitsu.dart';
import 'package:mangayomi/services/trackers/local_tracker.dart';
import 'package:mangayomi/services/trackers/myanimelist.dart';
import 'package:mangayomi/services/trackers/simkl.dart';
import 'package:mangayomi/services/trackers/tracker_sign_in.dart';
import 'package:mangayomi/services/trackers/trakt_tv.dart';

class Trackers {
  const Trackers({this.onSignedIn});

  final void Function()? onSignedIn;

  BaseTracker of(int syncId, [ItemType? itemType]) {
    final tracker = TrackerProviders.of(syncId)!;
    final signIn = TrackerSignIn(syncId, onSignedIn: onSignedIn);
    return switch (tracker) {
      TrackerProviders.myAnimeList => MyAnimeList(signIn, itemType),
      TrackerProviders.anilist => Anilist(signIn, itemType),
      TrackerProviders.kitsu => Kitsu(signIn, itemType),
      TrackerProviders.simkl => Simkl(signIn, itemType),
      TrackerProviders.trakt => TraktTv(signIn, itemType),
      TrackerProviders.local => LocalTracker(signIn, itemType),
      TrackerProviders.bangumi => BangumiTracker(signIn, itemType),
    };
  }
}
