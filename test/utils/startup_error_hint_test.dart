import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/utils/startup_error_hint.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  for (final (error, hint) in [
    ('MdbxError (35): Resource temporarily unavailable', l10n.startup_in_use),
    ('MdbxError (28): No space left on device', l10n.startup_storage_full),
    ('MdbxError (15): Block device required', l10n.startup_shared_disk),
    ('MdbxError (13): Permission denied', l10n.startup_not_allowed),
    ('Schema mismatch', null),
  ]) {
    test('$error: ${hint == null ? 'no hint' : 'what to do'}', () {
      expect(
        startupErrorHint(l10n, 'IsarError: Cannot open Environment: $error'),
        hint,
      );
    });
  }
}
