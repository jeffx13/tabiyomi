import 'dart:convert';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/services/trackers/tracker_sign_in.dart';

TrackPreference _account(int syncId, String username) => TrackPreference(
  syncId: syncId,
  username: username,
  oAuth: jsonEncode(
    OAuth(
      accessToken: 't',
      expiresIn: DateTime(2100).millisecondsSinceEpoch,
    ).toJson(),
  ),
);

void signIn(Isar db, int syncId, {required String username}) =>
    db.trackPreferences.putSync(_account(syncId, username));

TrackerSignIn signedIn(int syncId, {String username = '7'}) =>
    KeptSignIn(syncId, _account(syncId, username));

class KeptSignIn extends TrackerSignIn {
  KeptSignIn(super.syncId, this.account);

  @override
  TrackPreference? account;
  int saves = 0;

  @override
  Future<void> login(TrackPreference account) async {
    saves++;
    this.account = account;
  }

  @override
  Future<void> logout() async => account = null;
}
