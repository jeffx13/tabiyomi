import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/services/trackers/expiring_oauth_tracker.dart';
import 'package:mangayomi/services/trackers/local_tracker.dart';

import '../../support/trackers.dart';

class _Tracker extends LocalTracker with ExpiringOAuthTracker {
  _Tracker(super.signIn);

  @override
  String get trackerName => 'Test';
  int refreshes = 0;
  Future<OAuth?> Function() onRefresh = () async => null;

  @override
  Future<OAuth?> refreshOAuth(OAuth expired) {
    refreshes++;
    return onRefresh();
  }

  Future<String> token() => getAccessToken();
}

(_Tracker, KeptSignIn) _expired() {
  final signIn = KeptSignIn(
    7,
    TrackPreference(
      syncId: 7,
      username: 'mal-user',
      displayName: 'Mal User',
      avatarUrl: 'https://example.com/a.png',
      prefs: 'p',
      oAuth: '{"access_token":"old","refresh_token":"r1","expires_in":1}',
    ),
  );
  return (_Tracker(signIn), signIn);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a refreshed token is stored on the account as it is', () async {
    final (tracker, signIn) = _expired();
    tracker.onRefresh = () async =>
        OAuth(accessToken: 'new', refreshToken: 'r2');

    expect(await tracker.token(), 'new');

    final account = signIn.account!;
    expect(account.username, 'mal-user');
    expect(account.displayName, 'Mal User');
    expect(account.avatarUrl, 'https://example.com/a.png');
    expect(account.prefs, 'p');
    final stored = jsonDecode(account.oAuth!) as Map<String, dynamic>;
    expect(stored['access_token'], 'new');
    expect(stored['refresh_token'], 'r2');
  });

  test('callers that arrive together share one refresh', () async {
    final (tracker, signIn) = _expired();
    tracker.onRefresh = () async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return OAuth(accessToken: 'new', refreshToken: 'r2');
    };

    final tokens = await Future.wait([tracker.token(), tracker.token()]);

    expect(tokens, ['new', 'new']);
    expect(tracker.refreshes, 1);
    expect(signIn.saves, 1);
  });

  test('a refresh that fails for another reason keeps the account', () async {
    final (tracker, signIn) = _expired();
    tracker.onRefresh = () async => throw Exception('HTTP 500');

    await expectLater(tracker.token(), throwsException);

    expect(signIn.account, isNotNull);
    expect(signIn.saves, 0);
  });

  test('a refresh token the tracker rejects signs the account out', () async {
    final (tracker, signIn) = _expired();

    await expectLater(tracker.token(), throwsException);

    expect(signIn.account, isNull);
    expect(signIn.saves, 0);
  });
}
