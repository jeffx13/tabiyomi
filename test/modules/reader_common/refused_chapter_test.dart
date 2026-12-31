import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/eval/javascript/js_errors.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/modules/player/mixins/anime_player_session_mixin.dart';
import 'package:mangayomi/modules/player/utils/videos_ahead.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:mangayomi/services/get_video_list.dart';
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

Future<Chapter> _open(
  WidgetTester tester, {
  String at = '/',
  ItemType kind = ItemType.novel,
}) async {
  _asked = [];
  _over = 0;
  textAtHand = null;
  late Chapter chapter;
  await tester.runAsync(() async {
    await openTestDb();
    final manga = testManga(id: 1, itemType: kind, sourceId: 5, link: '/novel');
    chapter = Chapter(mangaId: 1, name: '第一百章', url: '/100')..id = 1;
    await isar.writeTxn(() async {
      await isar.sources.put(
        Source(
          id: 5,
          name: manga.source,
          lang: manga.lang,
          isAdded: true,
          itemType: kind,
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
        getVideoListProvider.overrideWith((_, _) async {
          final asked = Completer<String>();
          _asked.add(asked);
          final video = Video(await asked.future, 'One', '');
          return ([video], false, <String>[], null);
        }),
      ],
      child: testRouterApp(
        GoRouter(
          initialLocation: at,
          routes: [
            GoRoute(
              path: '/elsewhere',
              builder: (_, _) => const Text('Elsewhere'),
            ),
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
            for (final path in ['/novelReaderView', '/animePlayerView'])
              GoRoute(
                path: path,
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

Finder _toast(String text) => find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is ShioriToastCard || w is ShioriStandingToast,
  ),
  matching: find.textContaining(text),
);

Future<void> _go(WidgetTester tester) async {
  await tester.tap(find.text('Go'));
  await tester.pump();
}

Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  tearDown(ReaderChapterNavigation.reset);

  for (final kind in [ItemType.novel, ItemType.anime]) {
    testWidgets('one of a ${kind.name} its source refuses opens no page, and '
        'says why', (tester) async {
      await _open(tester, kind: kind);
      await _go(tester);
      _asked.single.completeError(_paid);
      await tester.pumpAndSettle();
      expect(_toast('这是起点的付费章节，要在起点 App 里购买'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(
        find.text('Other sources'),
        kind == ItemType.anime ? findsOneWidget : findsNothing,
      );
      expect(find.text('The title'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 11));
      expect(find.byType(ShioriToastCard), findsNothing);
      expect((textAtHand, VideosAhead.handedTo(1)), (null, null));
    });

    testWidgets('a slow one of a ${kind.name} says that it loads, and can be '
        'called off', (tester) async {
      await _open(tester, kind: kind);
      await _go(tester);
      await _wait(tester);
      expect(_toast('第一百章'), findsOneWidget);
      expect(_toast('Loading'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 50));
      _asked.single.complete('<p>Text</p>');
      await tester.pumpAndSettle();
      expect(find.text('The title'), findsOneWidget);
      expect(find.byType(ShioriStandingToast), findsNothing);
      expect(textAtHand, isNull);

      await _go(tester);
      if (_asked.length == 1) return;
      await _wait(tester);
      _asked.last.completeError('SocketException: Connection refused');
      await tester.pumpAndSettle();
      expect(_toast("Couldn't connect"), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await _wait(tester);
      expect(_toast('Loading'), findsOneWidget);
      _asked.last.complete('<p>Text</p>');
      await tester.pumpAndSettle();
      expect(find.text('Reading 1'), findsOneWidget);
      expect(find.byType(ShioriStandingToast), findsNothing);
    });
  }

  testWidgets('one that is there at once opens without a sign', (tester) async {
    await _open(tester);
    await _go(tester);
    await _go(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect((_asked.length, _over), (1, 0));
    _asked.single.complete('<p>Text</p>');
    await tester.pump();
    expect(find.byType(ShioriStandingToast), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Reading 1'), findsOneWidget);
    expect(textAtHand?.text, '<p>Text</p>');
  });

  testWidgets("the page of an episode is handed the videos that came", (
    tester,
  ) async {
    await _open(tester, kind: ItemType.anime);
    await _go(tester);
    _asked.single.complete('https://v.test/1');
    await tester.pumpAndSettle();
    expect(find.text('Reading 1'), findsOneWidget);
    final handed = VideosAhead.handedTo(1)!;
    final container = ProviderScope.containerOf(
      tester.element(find.text('Go')),
    );
    final (videos, _, _, _) = await container.read(
      getVideoListProvider(episode: handed).future,
    );
    expect((videos.single.url, _asked.length), ('https://v.test/1', 1));
    VideosForPage.taken();
    expect(VideosAhead.handedTo(1), isNull);
  });

  testWidgets('going elsewhere calls off what is asked for', (tester) async {
    await _open(tester);
    await _go(tester);
    await _wait(tester);
    GoRouter.of(tester.element(find.text('Go'))).go('/elsewhere');
    await tester.pumpAndSettle();
    expect(find.byType(ShioriStandingToast), findsNothing);
    _asked.single.complete('<p>Text</p>');
    await tester.pumpAndSettle();
    expect(find.text('Elsewhere'), findsOneWidget);
  });

  testWidgets('a reader gives way only to one that opens', (tester) async {
    await _open(tester, at: '/novelReaderView');
    await _go(tester);
    expect(ReaderChapterNavigation.isNavigatingToChapter, isFalse);
    _asked.single.completeError(_paid);
    await tester.pumpAndSettle();
    expect(_toast('这是起点的付费章节'), findsOneWidget);
    expect(find.text('Reading null'), findsOneWidget);
    expect(ReaderChapterNavigation.isNavigatingToChapter, isFalse);

    await _go(tester);
    _asked.last.complete('<p>Text</p>');
    await tester.pumpAndSettle();
    expect(find.text('Reading 1'), findsOneWidget);
    expect(ReaderChapterNavigation.isNavigatingToChapter, isTrue);
  });

  testWidgets('tried again after its reader was left it takes no page away', (
    tester,
  ) async {
    await _open(tester);
    await _go(tester);
    _asked.single.complete('<p>Text</p>');
    await tester.pumpAndSettle();
    await _go(tester);
    _asked.last.completeError('SocketException: Connection refused');
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.text('Go'))).pop();
    await tester.pumpAndSettle();
    ReaderChapterNavigation.reset();

    await tester.tap(find.text('Retry'));
    await tester.pump();
    _asked.last.complete('<p>Text</p>');
    await tester.pumpAndSettle();
    expect(find.text('Reading 1'), findsOneWidget);
    expect(ReaderChapterNavigation.isNavigatingToChapter, isFalse);
    GoRouter.of(tester.element(find.text('Go'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('The title'), findsOneWidget);
  });

  testWidgets('another copy starts where it was told to since', (tester) async {
    addTearDown(() => AnimePlayerSessionMixin.startsAt = null);
    await _open(tester, kind: ItemType.anime);
    AnimePlayerSessionMixin.startsAt = (1, const Duration(minutes: 3));
    await _go(tester);
    _asked.single.completeError('SocketException: Connection refused');
    await tester.pumpAndSettle();
    expect(AnimePlayerSessionMixin.startsAt, isNull);
    AnimePlayerSessionMixin.startsAt = (1, const Duration(minutes: 12));
    await tester.tap(find.text('Retry'));
    await tester.pump();
    _asked.last.complete('a');
    await tester.pumpAndSettle();
    expect(find.text('Reading 1'), findsOneWidget);
    expect(AnimePlayerSessionMixin.startsAt?.$2, const Duration(minutes: 12));
  });
}
