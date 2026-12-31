import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/modules/reader_common/widgets/chapter_transition_page.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

class _ByTitle extends ChapterNumberDisplay {
  @override
  Set<int> build() => {};
}

void main() {
  late Isar db;

  setUp(() async => db = await openTestDb());

  Future<AppLocalizations> pump(
    WidgetTester tester, {
    required String current,
    Chapter? chapter,
    String? next,
    ReaderMode mode = ReaderMode.vertical,
    double textScale = 1,
    Size size = const Size(400, 900),
  }) async {
    useScreen(tester, size);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chapterNumberDisplayProvider.overrideWith(_ByTitle.new),
          downloadedChapterIdsProvider.overrideWith((_) => Stream.value({})),
          pendingDownloadsProvider.overrideWith((_) => Stream.value({})),
        ],
        child: MaterialApp(
          theme: testTheme(brightness: Brightness.dark),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: ChapterTransitionPage(
              currentChapter:
                  chapter ?? Chapter(id: 1, mangaId: 1, name: current),
              nextChapter: next == null
                  ? null
                  : Chapter(id: 2, mangaId: 1, name: next),
              mangaName: 'Frieren',
              readerMode: mode,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return AppLocalizations.of(
      tester.element(find.byType(ChapterTransitionPage)),
    )!;
  }

  testWidgets('offers the next chapter as a button', (tester) async {
    final l10n = await pump(tester, current: 'Chapter 12', next: 'Chapter 13');
    expect(tester.takeException(), isNull);
    expect(
      find.widgetWithText(ShioriButton, l10n.next_chapter),
      findsOneWidget,
    );
    expect(find.text(l10n.missing_chapters(1)), findsNothing);
  });

  testWidgets('fits a phone on its side in a strip', (tester) async {
    final l10n = await pump(
      tester,
      current: 'Chapter 12',
      next: 'Chapter 13',
      size: const Size(852, 393),
    );
    expect(tester.takeException(), isNull);
    final last = tester.getRect(find.text(l10n.continue_to_next_chapter));
    expect(last.bottom, lessThan(393));
  });

  testWidgets('sets the chapters side by side, or one below the other when '
      'the text is large', (tester) async {
    Rect card(String name) => tester.getRect(find.text(name));
    await pump(
      tester,
      current: 'Chapter 12',
      next: 'Chapter 13',
      mode: ReaderMode.rtl,
    );
    expect(card('Chapter 13').right, lessThan(card('Chapter 12').left));

    await pump(
      tester,
      current: 'Chapter 12',
      next: 'Chapter 13',
      mode: ReaderMode.rtl,
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(card('Chapter 12').bottom, lessThan(card('Chapter 13').top));
  });

  testWidgets('flags chapters missing between the two', (tester) async {
    final l10n = await pump(tester, current: 'Chapter 12', next: 'Chapter 15');
    expect(find.text(l10n.missing_chapters(2)), findsOneWidget);
  });

  testWidgets('says whether the next chapter is on the device', (tester) async {
    Download record(int id, {required bool done}) => Download(
      id: id,
      succeeded: 0,
      failed: 0,
      total: 0,
      isDownload: done,
      isStartDownload: !done,
    );
    for (final (records, said) in [
      (<Download>[], null),
      ([record(1, done: true)], 'Not downloaded'),
      ([record(2, done: false)], 'Downloading'),
      ([record(1, done: true), record(2, done: true)], 'Downloaded'),
    ]) {
      db.writeTxnSync(() {
        db.downloads
          ..clearSync()
          ..putAllSync(records);
      });
      await tester.pumpWidget(const SizedBox());
      await pump(tester, current: 'Chapter 12', next: 'Chapter 13');
      expect(
        [
          for (final words in ['Not downloaded', 'Downloading', 'Downloaded'])
            if (find.textContaining(words).evaluate().isNotEmpty) words,
        ],
        [?said],
      );
    }
  });

  testWidgets('says that downloads were paused while it is up', (tester) async {
    addTearDown(() => downloadsPaused.value = false);
    db.writeTxnSync(
      () => db.downloads.putSync(
        Download(
          id: 2,
          succeeded: 0,
          failed: 0,
          total: 0,
          isDownload: false,
          isStartDownload: true,
        ),
      ),
    );
    await pump(tester, current: 'Chapter 12', next: 'Chapter 13');
    expect(find.textContaining('Downloading'), findsOneWidget);
    downloadsPaused.value = true;
    await tester.pump();
    expect(find.textContaining('Paused'), findsOneWidget);
  });

  testWidgets('where Downloaded only keeps the rest back, says so', (
    tester,
  ) async {
    final manga = testManga(id: 1);
    final chapters = [
      for (final n in [1, 2]) Chapter(id: n, mangaId: 1, name: 'Chapter $n'),
    ];
    db.writeTxnSync(() {
      db.settings.putSync(Settings()..downloadedOnlyMode = true);
      db.mangas.putSync(manga);
      for (final chapter in chapters) {
        db.chapters.putSync(chapter..manga.value = manga);
      }
    });
    for (final (last, title, why) in [
      (chapters[0], 'No more downloaded chapters', 'Downloaded only is on'),
      (chapters[1], 'No next chapter', 'You have finished reading'),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pump(tester, current: '', chapter: last);
      expect(find.text(title), findsOneWidget);
      expect(find.text(why), findsOneWidget);
    }
  });

  testWidgets('before a locked chapter, says what it takes', (tester) async {
    final manga = testManga(id: 1);
    final chapters = [
      for (final n in [1, 2])
        Chapter(
          id: n,
          mangaId: 1,
          name: 'Chapter $n',
          locked: n == 2 ? ChapterLock.membership : null,
        ),
    ];
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      for (final chapter in chapters) {
        db.chapters.putSync(chapter..manga.value = manga);
      }
    });
    await pump(tester, current: '', chapter: chapters[0]);
    expect(find.text('The next chapter is locked'), findsOneWidget);
    expect(find.text('Chapter 2 · Membership'), findsOneWidget);
  });

  testWidgets('at the end of a series, leads back to it, also where the '
      'swipe back is held for the page turn', (tester) async {
    final l10n = await pump(tester, current: 'Chapter 12');
    expect(find.text(l10n.no_next_chapter), findsOneWidget);
    final end = tester.widget(find.byType(ChapterTransitionPage));
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('library')),
        GoRoute(
          path: '/manga-reader/detail',
          builder: (_, state) => Text('the page of ${state.extra}'),
        ),
        GoRoute(
          path: '/reader',
          builder: (_, _) =>
              PopScope(canPop: false, child: Scaffold(body: end)),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [chapterNumberDisplayProvider.overrideWith(_ByTitle.new)],
        child: testRouterApp(router),
      ),
    );
    unawaited(router.push('/reader'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ShioriButton, l10n.back_to_series));
    await tester.pumpAndSettle();
    expect(find.text('the page of 1'), findsOneWidget);
  });
}
