import 'dart:convert';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/models/track_preference.dart';

void signIn(Isar db, int syncId, {required String username}) =>
    db.trackPreferences.putSync(
      TrackPreference(
        syncId: syncId,
        username: username,
        oAuth: jsonEncode(
          OAuth(
            accessToken: 't',
            expiresIn: DateTime(2100).millisecondsSinceEpoch,
          ).toJson(),
        ),
      ),
    );
