import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/modules/more/statistics/day_sums.dart';
import 'package:mangayomi/modules/more/statistics/days_tab.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  late Isar db;
  setUp(() async => db = await openTestDb());

  testWidgets('a title opens, also moved to another source, and one that is '
      'gone does not', (tester) async {
    final today = ReadingDay.dayOf(DateTime.now());
    db.writeTxnSync(() {
      for (final (id, name, lang, link) in [
        (1, 'One', 'fr', '/one'),
        (2, 'One', 'en', '/one'),
        (3, 'Moved', 'en', '/moved-here'),
      ]) {
        db.mangas.putSync(
          testManga(id: id, name: name)
            ..source = 'Demo'
            ..lang = lang
            ..link = link,
        );
      }
      for (final (i, (name, link)) in [
        ('One', '/one'),
        ('Moved', '/moved-from'),
        ('Gone', '/gone'),
      ].indexed) {
        db.readingDays.putSync(
          ReadingDay(
            day: today,
            name: name,
            source: 'Demo',
            lang: 'en',
            link: link,
            seconds: 600 - i,
          ),
        );
      }
    });
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: DaysTab()),
        ),
        GoRoute(
          path: '/manga-reader/detail',
          builder: (_, state) => Text('the page of ${state.extra}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    useScreen(tester, const Size(400, 1200));
    await tester.pumpWidget(ProviderScope(child: testRouterApp(router)));
    await pumpUntil(tester, () => find.text('Gone').evaluate().isNotEmpty);

    Future<String?> opens(String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      final page = find.textContaining('the page of').evaluate();
      if (page.isEmpty) return null;
      final said = (page.single.widget as Text).data;
      router.pop();
      await tester.pumpAndSettle();
      return said;
    }

    final opened = [
      for (final name in ['One', 'Moved', 'Gone']) await opens(name),
    ];
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    db.writeTxnSync(() => db.mangas.deleteAllSync([1, 2]));
    router.pop();
    await tester.pumpAndSettle();
    final after = await opens('One');
    await unmountAndClose(tester, db);
    expect(opened, ['the page of 2', 'the page of 3', null]);
    expect(after, isNull);
  });

  testWidgets('words saved counts the stretch that is picked', (tester) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final newYear = DateTime(today.year);
    db.writeTxnSync(() {
      db.vocabularyWords.putAllSync([
        for (final (word, at) in [('now', today), ('then', newYear)])
          VocabularyWord(
            word: word,
            lang: 'en',
            meaning: '',
            sentence: '',
            bookTitle: '',
            createdAt: at.millisecondsSinceEpoch,
          ),
      ]);
    });
    useScreen(tester, const Size(400, 1200));
    await tester.pumpWidget(
      ProviderScope(child: testApp(const Scaffold(body: DaysTab()))),
    );
    Finder figure(String count) => find.descendant(
      of: find
          .ancestor(of: find.text('words saved'), matching: find.byType(Column))
          .first,
      matching: find.text(count),
    );
    final week = barsOf(Stretch.week, today, 0).first;
    final thisWeek = newYear.isBefore(week) ? '1' : '2';
    await pumpUntil(
      tester,
      () => find.text('words saved').evaluate().isNotEmpty,
    );
    await pumpUntil(tester, () => figure(thisWeek).evaluate().isNotEmpty);
    await tester.tap(find.text('Year'));
    await tester.pumpAndSettle();
    expect(figure('2'), findsOneWidget);
    await unmountAndClose(tester, db);
  });
}
