import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/settings/player/audio_languages_sheet.dart';
import 'package:mangayomi/modules/widgets/row_handle.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/pump_until.dart';
import '../../../support/test_app.dart';
import '../../../support/test_db.dart';

void main() {
  setUp(openTestDb);

  testWidgets('a language dragged to the top is the first one, and once', (
    tester,
  ) async {
    useScreen(tester, const Size(393, 852));
    await settingsRepository.update(
      (s) => s.audioPreferredLanguages = 'ja,en,de',
    );
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAudioLanguagesSheet(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final handles = find.byType(RowHandle);
    final up =
        tester.getCenter(handles.at(0)) - tester.getCenter(handles.at(2));
    final finger = await tester.startGesture(tester.getCenter(handles.at(2)));
    for (var step = 0; step < 10; step++) {
      await finger.moveBy(up / 10 * 1.2);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();
    await handOverQueue(tester);
    expect(settingsRepository.current.audioPreferredLanguages, 'de,ja,en');
  });
}
