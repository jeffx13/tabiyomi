import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/log/logger.dart';

mixin ExpiringOAuthTracker on BaseTracker {
  String get trackerName;

  @protected
  Future<OAuth?> refreshOAuth(OAuth expired);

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
    final oAuth = OAuth.fromJson(
      jsonDecode(account!.oAuth!) as Map<String, dynamic>,
    );
    final expiresIn = DateTime.fromMillisecondsSinceEpoch(oAuth.expiresIn!);
    if (DateTime.now().isBefore(expiresIn)) return oAuth.accessToken!;
    return _refreshes[syncId] ??= _refresh(oAuth).whenComplete(() {
      _refreshes.remove(syncId);
    });
  }

  @override
  Future<bool> checkRefresh() async {
    try {
      await getAccessToken();
      return true;
    } catch (e, stack) {
      recordError(e, stack: stack, source: 'tracker', level: LogLevel.warning);
      return false;
    }
  }

  Future<String> _refresh(OAuth expired) async {
    final refreshed = await refreshOAuth(expired);
    if (refreshed == null) {
      await signIn.expired(trackerName);
      throw Exception(
        localizedMessage((l10n) => l10n.tracker_token_expired(trackerName)),
      );
    }
    // The old refresh token is used up, save before anything can fail
    if (account case final account?) {
      await signIn.login(account..oAuth = jsonEncode(refreshed.toJson()));
    }
    return refreshed.accessToken!;
  }
}
