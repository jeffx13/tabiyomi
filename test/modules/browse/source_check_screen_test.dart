import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/browse/source_check/source_check_screen.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/source_check.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  late Isar db;

  setUp(() async => db = await openTestDb());

  testWidgets('what the library hangs on comes first, and each source can be '
      'asked again and hidden', (tester) async {
    db.writeTxnSync(() {
      db.sources.putAllSync([
        for (final (id, name) in const [(1, 'Works'), (2, 'Few'), (3, 'Many')])
          Source(
            id: id,
            name: name,
            lang: 'en',
            itemType: ItemType.manga,
            isAdded: true,
          ),
      ]);
      db.mangas.putAllSync([
        for (final name in ['One', 'Two'])
          testManga(name: name, source: 'Many', sourceId: 3),
      ]);
      settingsRepository.putSync(
        settingsRepository.current
          ..sourceCheckReport = jsonEncode({
            'at': DateTime(2026, 5, 4, 10).millisecondsSinceEpoch,
            'results': {
              '1': {'ms': 840},
              '2': {'ms': 400, 'problem': 'siteNotFound'},
              '3': {'ms': 400, 'problem': 'refused', 'status': 403},
            },
          }),
      );
    });
    final before = sourceCheck;
    addTearDown(() => sourceCheck = before);
    sourceCheck = SourceCheck(
      ask: (_, _) async => MPages(
        list: [MManga(name: 'A', link: '/a')],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(child: testApp(const SourceCheckScreen())),
    );
    await pumpUntil(
      tester,
      () => find.text('2 sources need attention').evaluate().isNotEmpty,
    );
    double at(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(at('Many'), lessThan(at('Few')));
    expect(find.text('English · Manga · 2 titles'), findsOneWidget);
    expect(find.textContaining('The site refused the request'), findsOneWidget);
    expect(find.text('Works'), findsNothing);

    await tester.tap(find.text('1 source works'));
    await tester.pump();
    expect(find.text('0.8 s'), findsOneWidget);

    expect(find.text('Change source'), findsOneWidget);
    expect(find.text('Check again'), findsOneWidget);
    Future<void> menu(String action) async {
      await tester.tap(find.byTooltip('More').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(action).last);
      await tester.pumpAndSettle();
    }

    await menu('Details');
    expect(find.text('HTTP 403'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await menu('Hide source');
    await pumpUntil(tester, () => find.text('Many').evaluate().isEmpty);
    final undo = find.text('Undo').hitTestable();
    await pumpUntil(tester, () => undo.evaluate().isNotEmpty);
    await tester.tap(undo);
    await pumpUntil(tester, () => find.text('Many').evaluate().isNotEmpty);

    await menu('Check again');
    await pumpUntil(
      tester,
      () => find.text('1 source needs attention').evaluate().isNotEmpty,
    );
    expect(find.text('2 sources work'), findsOneWidget);
    await unmountAndClose(tester, db);
  });

  testWidgets('sources shown again are asked at once', (tester) async {
    final hidden = Source(
      id: 1,
      name: 'Hidden',
      lang: 'en',
      itemType: ItemType.manga,
      isAdded: true,
      isActive: false,
    );
    db.writeTxnSync(() => db.sources.putSync(hidden));
    final before = sourceCheck;
    addTearDown(() => sourceCheck = before);
    sourceCheck = SourceCheck(
      ask: (_, _) async => MPages(
        list: [MManga(name: 'A', link: '/a')],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(child: testApp(const SourceCheckScreen())),
    );
    await pumpUntil(
      tester,
      () => find.text('Your sources are all hidden').evaluate().isNotEmpty,
    );
    await sourceRepository.change([hidden], (s) => s.isActive = true);
    await pumpUntil(
      tester,
      () => find.text('1 source works').evaluate().isNotEmpty,
    );
    await unmountAndClose(tester, db);
  });
}
