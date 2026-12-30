import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/eval/javascript/js_errors.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

final _paid = SourceFailure(
  ExtensionError(
    sourceName: '起点中文网',
    whileDoing: 'loading content',
    reported: 'Error: 这是起点的付费章节，要在起点 App 里购买',
  ),
  SourceProblem.extension,
);

late List<Completer<String>> _asked;

late int _over;

Future<Chapter> _open(WidgetTester tester, {String at = '/'}) async {
  _asked = [];
  _over = 0;
  textAtHand = null;
  late Chapter chapter;
  await tester.runAsync(() async {
    await openTestDb();
    final manga = testManga(
      id: 1,
      itemType: ItemType.novel,
      sourceId: 5,
      link: '/novel',
    );
    chapter = Chapter(mangaId: 1, name: '第一百章', url: '/100')..id = 1;
    await isar.writeTxn(() async {
      await isar.sources.put(
        Source(
          id: 5,
          name: manga.source,
          lang: manga.lang,
          isAdded: true,
          itemType: ItemType.novel,
        ),
      );
      await isar.mangas.put(manga);
      await isar.chapters.put(chapter);
      chapter.manga.value = manga;
      await chapter.manga.save();
    });
  });
  Widget page(BuildContext context, String name, void Function() go) =>
      Scaffold(
        body: Column(
          children: [
            Text(name),
            TextButton(onPressed: go, child: const Text('Go')),
          ],
        ),
      );
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        getHtmlContentProvider.overrideWith((_, _) async {
          final asked = Completer<String>();
          _asked.add(asked);
          return (await asked.future, null);
        }),
      ],
      child: testRouterApp(
        GoRouter(
          initialLocation: at,
          routes: [
            GoRoute(
              path: '/',
              builder: (context, _) => page(
                context,
                'The title',
                () => pushMangaReaderView(
                  context: context,
                  chapter: chapter,
                ).whenComplete(() => _over++),
              ),
            ),
            GoRoute(
              path: '/novelReaderView',
              builder: (context, state) =>
                  page(context, 'Reading ${state.extra}', () {
                    ReaderChapterNavigation.markNavigatingToChapter();
                    unawaited(
                      pushReplacementMangaReaderView(
                        context: context,
                        chapter: chapter,
                      ),
                    );
                  }),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return chapter;
}

void main() {
  tearDown(ReaderChapterNavigation.reset);

  testWidgets('a chapter its source refuses opens no reader, and says why', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.text('Go'));
    await tester.pump();
    _asked.single.completeError(_paid);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ShioriDialog, '第一百章'), findsOneWidget);
    expect(find.text('这是起点的付费章节，要在起点 App 里购买'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('The title'), findsOneWidget);
    expect(textAtHand, isNull);
  });

  testWidgets('one that is there at once opens without a sign', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Go'));
    await tester.tap(find.text('Go'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_over, 0);
    _asked.single.complete('<p>Text</p>');
    await tester.pump();
    expect(find.byType(ShioriDialog), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Reading 1'), findsOneWidget);
    expect(textAtHand?.text, '<p>Text</p>');
  });

  testWidgets('a slow one says that it loads, and can be called off', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.text('Go'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.widgetWithText(ShioriDialog, 'Loading'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 50));
    _asked.single.complete('<p>Text</p>');
    await tester.pumpAndSettle();
    expect(find.text('The title'), findsOneWidget);

    await tester.tap(find.text('Go'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    _asked.last.completeError('SocketException: Connection refused');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.text('Loading'), findsOneWidget);
    _asked.last.complete('<p>Text</p>');
    await tester.pumpAndSettle();
    expect(find.text('Reading 1'), findsOneWidget);
    expect(find.byType(ShioriDialog), findsNothing);
  });

  testWidgets('a reader gives way only to one that opens', (tester) async {
    await _open(tester, at: '/novelReaderView');
    await tester.tap(find.text('Go'));
    await tester.pump();
    expect(ReaderChapterNavigation.isNavigatingToChapter, isFalse);
    _asked.single.completeError(_paid);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Reading null'), findsOneWidget);
    expect(ReaderChapterNavigation.isNavigatingToChapter, isFalse);

    await tester.tap(find.text('Go'));
    await tester.pump();
    _asked.last.complete('<p>Text</p>');
    await tester.pumpAndSettle();
    expect(find.text('Reading 1'), findsOneWidget);
    expect(ReaderChapterNavigation.isNavigatingToChapter, isTrue);
  });
}
