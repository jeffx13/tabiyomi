import 'package:isar_community/isar.dart';
part 'track_preference.g.dart';

@collection
@Name("Track Preference")
class TrackPreference {
  Id? syncId;

  String? username;

  /// The name to show, AniList's username is a numeric id
  String? displayName;

  String? avatarUrl;

  String? oAuth;

  String? prefs;

  TrackPreference({
    this.syncId,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.oAuth,
    this.prefs,
  });

  TrackPreference.fromJson(Map<String, dynamic> json) {
    syncId = json['syncId'];
    username = json['username'];
    displayName = json['displayName'];
    avatarUrl = json['avatarUrl'];
    oAuth = json['oAuth'];
    prefs = json['prefs'];
  }

  Map<String, dynamic> toJson() => {
    'syncId': syncId,
    'username': username,
    'displayName': displayName,
    'avatarUrl': avatarUrl,
    'oAuth': oAuth,
    'prefs': prefs,
  };
}
