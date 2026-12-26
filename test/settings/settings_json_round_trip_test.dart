import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/settings.dart';

Settings roundTrip(Settings settings) => Settings.fromJson(
  jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>,
);

void main() {
  test('a default Settings round-trips to the same JSON', () {
    final defaults = jsonDecode(jsonEncode(Settings().toJson()));

    expect(jsonDecode(jsonEncode(roundTrip(Settings()).toJson())), defaults);
  });

  test('a key that is missing or null reads as on a new install', () {
    final read = Settings.fromJson({'userAgent': null, 'themeIsDark': null});

    expect(jsonEncode(read.toJson()), jsonEncode(Settings().toJson()));
  });

  test(
    'a new install has the mpv config off, as a restored backup reads it',
    () {
      expect(Settings().useMpvConfig, isFalse);
      expect(roundTrip(Settings()).useMpvConfig, isFalse);
    },
  );
}
