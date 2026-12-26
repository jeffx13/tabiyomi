import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/utils/localized_message.dart';

mixin ExpiringOAuthTracker {
  int get syncId;
  dynamic get widgetRef;

  String get trackerName;

  @protected
  Future<OAuth?> refreshOAuth(OAuth expired);

  @protected
  Future<void> saveRefreshedOAuth(OAuth oAuth) async {
    final account = widgetRef.read(tracksProvider(syncId: syncId));
    if (account == null) return;
    await widgetRef
        .read(tracksProvider(syncId: syncId).notifier)
        .login(account..oAuth = jsonEncode(oAuth.toJson()));
  }

  @protected
  OAuth buildExpiringOAuth(Map<String, dynamic> json, String clientId) {
    return OAuth.fromJson(json)
      ..expiresIn = DateTime.now()
          .add(Duration(seconds: json['expires_in']))
          .millisecondsSinceEpoch
      ..clientId = clientId;
  }

  static final _refreshes = <int, Future<String>>{};

  @protected
  Future<String> getAccessToken() async {
    final track = widgetRef.read(tracksProvider(syncId: syncId));
    final oAuth = OAuth.fromJson(
      jsonDecode(track!.oAuth!) as Map<String, dynamic>,
    );
    final expiresIn = DateTime.fromMillisecondsSinceEpoch(oAuth.expiresIn!);
    if (DateTime.now().isBefore(expiresIn)) return oAuth.accessToken!;
    return _refreshes[syncId] ??= _refresh(oAuth).whenComplete(() {
      _refreshes.remove(syncId);
    });
  }

  Future<String> _refresh(OAuth expired) async {
    final tracks = widgetRef.read(tracksProvider(syncId: syncId).notifier);
    final refreshed = await refreshOAuth(expired);
    if (refreshed == null) {
      await tracks.logout();
      final expired = localizedMessage(
        (l10n) => l10n.tracker_token_expired(trackerName),
      );
      botToast(expired);
      throw Exception(expired);
    }
    await saveRefreshedOAuth(refreshed);
    return refreshed.accessToken!;
  }
}
