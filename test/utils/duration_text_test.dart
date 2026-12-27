import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations_en.dart';
import 'package:mangayomi/utils/duration_text.dart';

void main() {
  final l10n = AppLocalizationsEn();

  test('to the nearest minute, without the empty units', () {
    expect(durationText(l10n, 0), '0 min');
    expect(durationText(l10n, -5), '0 min');
    expect(durationText(l10n, 5), '1 min');
    expect(durationText(l10n, 220), '4 min');
    expect(durationText(l10n, 3590), '1 h');
    expect(durationText(l10n, 3600), '1 h');
    expect(durationText(l10n, 12 * 3600 + 5 * 60), '12 h 5 min');
    expect(durationText(l10n, 2 * 86400 + 3 * 3600 + 5 * 60), '2 d 3 h 5 min');
  });
}
