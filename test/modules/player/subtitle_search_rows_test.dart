import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/modules/player/find_subtitles/subtitle_keys_rows.dart';
import 'package:mangayomi/modules/player/find_subtitles/subtitle_providers.dart';
import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/subtitles/subtitle_keys.dart';
import 'package:mangayomi/services/subtitles/subtitle_options.dart';
import 'package:mangayomi/services/subtitles/subtitle_source.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';

void main() {
  setUp(() async {
    await openTestDb();
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> pump(WidgetTester tester) async {
    useScreen(tester, const Size(393, 852));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subtitleNetProvider.overrideWithValue(
            ServiceNet(
              client: MockClient((_) async => http.Response('[]', 200)),
            ),
          ),
        ],
        child: testApp(
          const Scaffold(
            body: SingleChildScrollView(child: SubtitleSearchRows()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a key for Jimaku brings Japanese along', (tester) async {
    await pump(tester);
    expect(find.text('English, 简体中文, 繁體中文'), findsOneWidget);
    await tester.tap(find.text('Jimaku'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'a key');
    await tester.tap(find.text('Save'));
    await handOverQueue(tester);
    await tester.pumpAndSettle();
    expect(find.text('Added'), findsOneWidget);
    expect(find.text('English, 简体中文, 繁體中文, 日本語'), findsOneWidget);
    expect(SubtitleOptions.read().languages, [
      'en',
      'zh-Hans',
      'zh-Hant',
      'ja',
    ]);
    expect(await SubtitleKeys.read(SubtitleSourceId.jimaku), 'a key');
  });

  testWidgets('languages are taken out down to the last one', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Search languages'));
    await tester.pumpAndSettle();
    for (final left in const [2, 1]) {
      await tester.tap(find.byTooltip('Remove').first);
      await handOverQueue(tester);
      await tester.pumpAndSettle();
      expect(SubtitleOptions.read().languages, hasLength(left));
    }
    expect(find.byTooltip('Remove'), findsNothing);
    expect(SubtitleOptions.read().languages, ['zh-Hant']);
  });
}
