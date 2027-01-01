import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/reader_common/widgets/episode_picture.dart';
import 'package:mangayomi/modules/library/library_screen.dart';
import 'package:mangayomi/modules/library/library_search.dart';
import 'package:mangayomi/modules/title/manga_detail_main.dart';
import 'package:mangayomi/modules/title/widgets/chapter_count_header.dart';
import 'package:mangayomi/modules/title/widgets/chapter_list_tile_widget.dart';
import 'package:mangayomi/modules/title/widgets/download_quick_menu.dart';
import 'package:mangayomi/modules/title/widgets/read_action.dart';
import 'package:mangayomi/modules/title/widgets/source_trouble.dart';
import 'package:mangayomi/modules/title/tv/widgets/tv_detail_left_info.dart';
import 'package:mangayomi/modules/widgets/locked_row.dart';
import 'package:mangayomi/providers/show_info_provider.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

import '../../support/connectivity.dart';
import '../../support/platform.dart';
import '../../support/pump_until.dart';
import '../../support/status_bar.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';
import '../../support/titles.dart';

void main() {
  late Isar db;

  setUp(() async {
    db = await openTestDb();
    final manga = Manga(
      source: 'Demo',
      author: 'Author',
      artist: '',
      genre: const ['Drama'],
      imageUrl: null,
      lang: 'en',
      link: '/series',
      name: 'Series',
      status: Status.ongoing,
      description: 'A description.',
      sourceId: null,
      favorite: true,
    );
    await db.writeTxn(() async {
      await db.mangas.put(manga);
      for (var i = 3; i >= 1; i--) {
        final chapter = Chapter(
          mangaId: manga.id,
          name: 'Chapter $i',
          isRead: i == 1,
        );
        await db.chapters.put(chapter);
        chapter.manga.value = manga;
        await chapter.manga.save();
      }
    });
  });

  Future<void> open(
    WidgetTester tester,
    Size size, {
    List<Override> overrides = const [],
  }) async {
    useScreen(tester, size);
    final manga = db.mangas.where().findFirstSync();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: overrides,
        child: testApp(
          MangaReaderDetail(mangaId: manga!.id!),
          theme: testTheme(brightness: Brightness.dark)
              .copyWith(platform: TargetPlatform.iOS),
        ),
      ),
    );
    await pumpUntil(
      tester,
      () => find.byType(CustomScrollView).evaluate().isNotEmpty,
    );
  }

  Future<void> withSource(WidgetTester tester, {required int lastUpdate}) =>
      tester.runAsync(
        () => db.writeTxn(() async {
          await db.sources.put(
            Source(
              id: 1,
              name: 'Demo',
              lang: 'en',
              baseUrl: 'https://demo.test',
              isAdded: true,
              sourceCode: '',
            ),
          );
          final manga = (await db.mangas.where().findFirst())!;
          await db.mangas.put(manga..lastUpdate = lastUpdate);
        }),
      );

  MManga answer(int count) => MManga(
    name: 'Series',
    link: '/series',
    chapters: [
      for (var i = count; i >= 1; i--)
        MChapter(name: 'Chapter $i', url: '/series/$i'),
    ],
  );

  testWidgets('opens on a fresh database and offers the next chapter', (
    tester,
  ) async {
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    await open(tester, const Size(400, 900));
    expect(tester.takeException(), isNull);
    expect(find.text('Series'), findsWidgets);
    double top(Finder found) =>
        found.evaluate().isEmpty ? -1 : tester.getTopLeft(found.first).dy;
    await pumpUntil(tester, () => find.text('Chapter 3').evaluate().isNotEmpty);
    final order = [
      top(find.text('Continue · Chapter 2')),
      top(find.text('In library')),
      top(find.byType(SelectableText)),
      top(find.text('Drama')),
      top(find.text('3 chapters')),
      top(find.text('Chapter 3')),
    ];
    final row = [top(find.text('In library')), top(find.text('Tracking'))];
    final found = [
      for (final finder in [
        find.text('Website'),
        find.bySemanticsLabel('Go to 2'),
        find.text('More filters'),
        find.byIcon(Symbols.swap_vert_rounded),
      ])
        finder.evaluate().length,
    ];
    await unmountAndClose(tester, db);
    expect(order, everyElement(greaterThan(0)));
    expect(order, orderedEquals([...order]..sort()));
    expect(found, [1, 1, 0, 1]);
    expect(row.last, row.first);
  });

  testWidgets('the Groups chip leaves a scanlation group out', (tester) async {
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    await tester.runAsync(
      () => db.writeTxn(() async {
        for (final chapter in await db.chapters.where().findAll()) {
          await db.chapters.put(
            chapter..scanlator = chapter.name == 'Chapter 3' ? 'Owl' : 'Fox',
          );
        }
      }),
    );
    await open(tester, const Size(400, 900));
    final chip = find.text('Groups', skipOffstage: false);
    await pumpUntil(tester, () => chip.evaluate().isNotEmpty);
    await tester.ensureVisible(chip);
    await tester.pump();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Owl').last);
    await tester.pump();
    await tester.tap(find.text('Filter'));
    await pumpUntil(
      tester,
      () => find
          .text('Groups \u00b7 1/2', skipOffstage: false)
          .evaluate()
          .isNotEmpty,
      what: 'the chip to count them',
    );
    final left = find.text('Chapter 3').evaluate().length;
    await unmountAndClose(tester, db);
    expect(left, 0);
  });

  testWidgets('an opened description and opened tags stay open while the '
      'list is scrolled away', (tester) async {
    await tester.runAsync(
      () => db.writeTxn(() async {
        final manga = (await db.mangas.where().findFirst())!;
        await db.mangas.put(
          manga
            ..description = List.filled(60, 'A long story.').join(' ')
            ..genre = [for (var i = 1; i <= 10; i++) 'Genre $i'],
        );
        for (var i = 4; i <= 60; i++) {
          final chapter = Chapter(mangaId: manga.id, name: 'Chapter $i');
          await db.chapters.put(chapter);
          chapter.manga.value = manga;
          await chapter.manga.save();
        }
      }),
    );
    await open(tester, const Size(400, 900));
    final description = find.byType(SelectableText);
    await pumpUntil(tester, () => description.evaluate().isNotEmpty);
    await tester.tap(find.text('+4'));
    await tester.pumpAndSettle();
    await tester.tap(description);
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final place = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView).first)
        .controller!;
    place.jumpTo(3000);
    await tester.pumpAndSettle();
    place.jumpTo(0);
    await tester.pumpAndSettle();
    final shown = tester
        .widget<SelectableText>(description)
        .textSpan!
        .toPlainText(includeSemanticsLabels: false);
    final tag = find.text('Genre 10').evaluate().length;
    await unmountAndClose(tester, db);
    expect(shown, endsWith('Less'));
    expect(tag, 1);
  });

  testWidgets('Go to names the chapter the button opens, and follows it', (
    tester,
  ) async {
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    await tester.runAsync(
      () => db.writeTxn(() async {
        final manga = (await db.mangas.where().findFirst())!;
        final last = (await db.chapters
            .filter()
            .nameEqualTo('Chapter 3')
            .findFirst())!;
        for (final chapter in await db.chapters.where().findAll()) {
          await db.chapters.put(chapter..isRead = true);
        }
        final history = History(
          mangaId: manga.id,
          chapterId: last.id,
          itemType: ItemType.manga,
          date: '1',
        )..chapter.value = last;
        await db.historys.put(history);
        await history.chapter.save();
      }),
    );
    await open(tester, const Size(400, 900));
    Finder jump(int number) => find.bySemanticsLabel('Go to $number');
    await pumpUntil(tester, () => jump(1).evaluate().isNotEmpty);
    final again = find.text('Read again · Chapter 1').evaluate().length;
    await whilePumping(
      tester,
      () => db.writeTxn(() async {
        final second = (await db.chapters
            .filter()
            .nameEqualTo('Chapter 2')
            .findFirst())!;
        await db.chapters.put(second..isRead = false);
        final history = (await db.historys.where().findFirst())!;
        history
          ..chapterId = second.id
          ..date = '2'
          ..chapter.value = second;
        await db.historys.put(history);
        await history.chapter.save();
      }),
    );
    await pumpUntil(tester, () => jump(2).evaluate().isNotEmpty);
    final label = find.text('Continue · Chapter 2').evaluate().length;
    final here = find.text('You are here').evaluate().length;
    await unmountAndClose(tester, db);
    expect((again, label, here), (1, 1, 1));
  });

  testWidgets('the count row keeps its buttons in line however narrow', (
    tester,
  ) async {
    final manga = (await tester.runAsync(() => db.mangas.where().findFirst()))!;
    manga.chapters.loadSync();
    final asked = <String>[];
    for (final (width, scale) in [(700.0, 1.0), (320.0, 1.0), (320.0, 2.0)]) {
      await tester.pumpWidget(
        ProviderScope(
          child: testApp(
            Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: MediaQuery(
                    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                    child: ChapterCountHeader(
                      manga: manga,
                      listed: 3,
                      isLocalArchive: true,
                      current: manga.chapters.firstWhere(
                        (c) => c.name == 'Chapter 2',
                      ),
                      onCurrent: () => asked.add('current'),
                      onNumber: () => asked.add('number'),
                      onSort: () => asked.add('sort'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final buttons = [
        for (final icon in [
          Symbols.add_rounded,
          Symbols.tag_rounded,
          Symbols.swap_vert_rounded,
        ])
          tester.getCenter(find.byIcon(icon)),
      ];
      expect({for (final at in buttons) at.dy}, hasLength(1));
      expect(buttons.last.dx, greaterThan(width - 60));
    }
    await tester.tap(find.byIcon(Symbols.tag_rounded));
    await tester.longPress(find.byIcon(Symbols.tag_rounded));
    await tester.tap(find.text('3 chapters'));
    await tester.tap(find.byIcon(Symbols.swap_vert_rounded));
    await unmountAndClose(tester, db);
    expect(asked, ['current', 'number', 'number', 'sort']);
  });

  testWidgets('the order opens the sheet and is off while selecting', (
    tester,
  ) async {
    await open(tester, const Size(400, 900));
    final order = find.byIcon(Symbols.swap_vert_rounded);
    await pumpUntil(tester, () => find.text('Chapter 2').evaluate().isNotEmpty);
    await tester.tap(order);
    await tester.pumpAndSettle();
    final sheet =
        find.text('By name').evaluate().length +
        find.text('In order').evaluate().length;
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Chapter 2'));
    await tester.pump(const Duration(seconds: 1));
    final off = order.hitTestable().evaluate().length;
    await unmountAndClose(tester, db);
    expect(sheet, greaterThan(0));
    expect(off, 0);
  });

  testWidgets('"Unread" with nothing unread says so', (tester) async {
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    await tester.runAsync(
      () => db.writeTxn(() async {
        for (final chapter in await db.chapters.where().findAll()) {
          await db.chapters.put(chapter..isRead = true);
        }
      }),
    );
    await open(tester, const Size(400, 900));
    await pumpUntil(tester, () => find.text('Chapter 2').evaluate().isNotEmpty);
    await tester.tap(find.byType(DownloadQuickMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unread').last);
    await tester.pumpAndSettle();
    final said = find.text('Nothing unread to download').evaluate().length;
    // Let the toast expire, messages outlive a test's app
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    await unmountAndClose(tester, db);
    expect(said, 1);
  });

  testWidgets('with Downloaded only on, the list has what is downloaded, and '
      'its chip says so and ends it', (tester) async {
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    await tester.runAsync(
      () => db.writeTxn(() async {
        await db.settings.put(Settings()..downloadedOnlyMode = true);
        final second = await db.chapters
            .filter()
            .nameEqualTo('Chapter 2')
            .findFirst();
        await db.downloads.put(
          Download(
            id: second!.id,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: false,
          ),
        );
      }),
    );
    List<int> listed() => [
      for (var n = 3; n > 0; n--)
        if (find
            .descendant(
              of: find.byType(ChapterListTileWidget),
              matching: find.text('Chapter $n'),
            )
            .evaluate()
            .isNotEmpty)
          n,
    ];
    bool lit() => tester
        .widget<FilterChip>(
          find.ancestor(
            of: find.textContaining('Downloaded · '),
            matching: find.byType(FilterChip),
          ),
        )
        .selected;
    final chip = find.textContaining('Downloaded · 1');
    await open(tester, const Size(400, 900));
    await pumpUntil(tester, () => chip.evaluate().isNotEmpty);
    final narrowed = (listed(), lit());

    await tester.tap(chip);
    await pumpUntil(
      tester,
      () => find.text('Downloaded only turned off').evaluate().isNotEmpty,
    );
    final ended = (listed(), lit());
    await pumpFrames(tester, 20);
    await tester.tap(find.text('Undo'));
    await pumpUntil(tester, () => listed().length == 1);

    await whilePumping(tester, () => db.writeTxn(() => db.downloads.clear()));
    await pumpUntil(tester, () => listed().isEmpty);
    final said = find.text('Nothing matches the filters').evaluate().length;
    await tester.ensureVisible(find.text('Clear filters'));
    await pumpFrames(tester, 5);
    await tester.tap(find.text('Clear filters'));
    await pumpUntil(tester, () => listed().isNotEmpty);
    await tester.pump(const Duration(minutes: 1));
    await unmountAndClose(tester, db);
    expect(narrowed.$1, [2]);
    expect(ended.$1, [3, 2, 1]);
    expect((narrowed.$2, ended.$2, said), (true, false, 1));
  });

  testWidgets('a title whose source is gone does not say to pull', (
    tester,
  ) async {
    await tester.runAsync(() => db.writeTxn(() => db.chapters.clear()));
    await open(tester, const Size(400, 900));
    await pumpUntil(
      tester,
      () => find.textContaining("isn't installed").evaluate().isNotEmpty,
    );
    final pull = find.text('Pull down to ask the source again.').evaluate();
    await unmountAndClose(tester, db);
    expect(pull, isEmpty);
  });

  testWidgets('a pull shows one spinner', (tester) async {
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    final gate = Completer<MManga>();
    var asked = 0;
    await open(
      tester,
      const Size(400, 900),
      overrides: [
        getDetailProvider.overrideWith((ref, args) {
          asked++;
          return gate.future;
        }),
      ],
    );
    await pumpUntil(tester, () => find.text('Chapter 3').evaluate().isNotEmpty);
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 400),
      1000,
    );
    await pumpUntil(tester, () => asked > 0);
    await tester.pump(const Duration(seconds: 1));
    final spinners = find.byType(RefreshProgressIndicator).evaluate().length;
    gate.complete(answer(4));
    await pumpUntil(tester, () => find.text('Chapter 4').evaluate().isNotEmpty);
    await unmountAndClose(tester, db);
    expect(spinners, 1);
  });

  testWidgets('on a TV Play says what is locked, and does nothing', (
    tester,
  ) async {
    debugIsTvOverride = true;
    addTearDown(() => debugIsTvOverride = null);
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    await tester.runAsync(
      () => db.writeTxn(() async {
        final manga = (await db.mangas.where().findFirst())!;
        await db.mangas.put(manga..itemType = ItemType.anime);
        for (final row in await db.chapters.where().findAll()) {
          await db.chapters.put(
            row
              ..isRead = row.name == 'Chapter 1'
              ..locked = row.name == 'Chapter 1'
                  ? null
                  : ChapterLock.membership,
          );
        }
      }),
    );
    useScreen(tester, const Size(960, 540));
    final manga = await tester.runAsync(() => db.mangas.where().findFirst());
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          getDetailProvider.overrideWith(
            (ref, args) => Completer<MManga>().future,
          ),
        ],
        child: testApp(MangaReaderDetail(mangaId: manga!.id!)),
      ),
    );
    final play = find.ancestor(
      of: find.text('Chapter 2  ·  Membership'),
      matching: find.byType(TvDetailActionButton),
    );
    await pumpUntil(tester, () => play.evaluate().isNotEmpty);
    final does = tester.widget<TvDetailActionButton>(play).onPressed;
    final marks = find.byType(LockMark).evaluate().length;
    await unmountAndClose(tester, db);
    expect((does, marks), (null, 2));
  });

  testWidgets("the TV's anime page says why a title did not load", (
    tester,
  ) async {
    debugIsTvOverride = true;
    addTearDown(() => debugIsTvOverride = null);
    await tester.runAsync(
      () => db.writeTxn(() async {
        await db.chapters.clear();
        final manga = (await db.mangas.where().findFirst())!;
        await db.mangas.put(manga..itemType = ItemType.anime);
        await db.sources.put(
          Source(
            id: 1,
            name: 'Demo',
            lang: 'en',
            itemType: ItemType.anime,
            isAdded: true,
            sourceCode: '',
          ),
        );
      }),
    );
    final gate = Completer<MManga>();
    useScreen(tester, const Size(960, 540));
    final manga = await tester.runAsync(() => db.mangas.where().findFirst());
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [getDetailProvider.overrideWith((ref, args) => gate.future)],
        child: testApp(MangaReaderDetail(mangaId: manga!.id!)),
      ),
    );
    await pumpUntil(
      tester,
      () => find.byType(RefreshProgressIndicator).evaluate().isNotEmpty,
    );
    gate.completeError(Exception('HTTP 503'));
    await pumpUntil(
      tester,
      () => find.textContaining('HTTP 503').evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(seconds: 30));
    await unmountAndClose(tester, db);
  });

  for (final tv in [false, true]) {
    testWidgets("a title that takes another's place closes its page alone, "
        '${tv ? 'on a TV' : 'on a phone'}', (tester) async {
      debugIsTvOverride = tv;
      addTearDown(() => debugIsTvOverride = null);
      Source source(int id) => Source(
        id: id,
        name: 'Source $id',
        lang: 'en',
        itemType: ItemType.anime,
        isAdded: true,
        sourceCode: '',
      );
      Manga title(int source, {required bool favorite}) => testManga(
        name: 'Show',
        itemType: ItemType.anime,
        sourceId: source,
        source: 'Source $source',
        link: '/$source',
        favorite: favorite,
      );
      final held = title(1, favorite: true);
      final found = title(2, favorite: false);
      await tester.runAsync(
        () => db.writeTxn(() async {
          await db.sources.putAll([source(1), source(2)]);
          await db.mangas.putAll([held, found]);
        }),
      );
      useScreen(tester, tv ? const Size(960, 540) : const Size(400, 900));
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Text('Browse page')),
          GoRoute(path: '/list', builder: (_, _) => const Text('List page')),
          GoRoute(
            path: '/title',
            builder: (_, _) => MangaReaderDetail(mangaId: found.id!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            getDetailProvider.overrideWith(
              (ref, args) async => MManga(
                name: 'Show',
                link: '/2',
                chapters: [MChapter(name: 'Episode 1', url: '/2/1')],
              ),
            ),
          ],
          child: testRouterApp(router),
        ),
      );
      unawaited(router.push('/list'));
      await tester.pumpAndSettle();
      unawaited(router.push('/title'));
      final add = find.text('Add to library');
      await pumpUntil(tester, () => add.hitTestable().evaluate().isNotEmpty);
      await tester.tap(add);
      final change = find.widgetWithText(ShioriButton, 'Change source');
      await pumpUntil(tester, () => change.hitTestable().evaluate().isNotEmpty);
      await tester.tap(change);
      await pumpUntil(
        tester,
        () => find.byType(MangaReaderDetail).evaluate().isEmpty,
        what: 'the page to close',
      );
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('List page').hitTestable(), findsOneWidget);
      expect(db.mangas.getSync(held.id!)!.source, 'Source 2');
      await unmountAndClose(tester, db);
    });
  }

  testWidgets('a tag searched in the library leaves its title a Back away', (
    tester,
  ) async {
    useScreen(tester, const Size(400, 900));
    final id = db.mangas.where().findFirstSync()!.id!;
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('Library page')),
        GoRoute(
          path: '/title',
          builder: (_, _) => MangaReaderDetail(mangaId: id),
        ),
        GoRoute(
          path: '/librarySearch',
          builder: (_, state) {
            final (kind, search) = state.extra! as (ItemType, LibrarySearch);
            return LibraryScreen(itemType: kind, search: search, pushed: true);
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(child: testRouterApp(router)));
    unawaited(router.push('/title'));
    Future<void> search() async {
      final tag = find.text('Drama').hitTestable();
      await pumpUntil(tester, () => tag.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(tag);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Search genre in library'));
      await pumpUntil(
        tester,
        () => find.text('MANGA · 1').hitTestable().evaluate().isNotEmpty,
      );
    }

    for (final back in <Future<void> Function()>[
      () => tester.tap(find.byTooltip('Back').hitTestable()),
      () => tester.binding.handlePopRoute(),
    ]) {
      await search();
      expect(tester.testTextInput.isVisible, isFalse, reason: 'the keyboard');
      await back();
      await tester.pumpAndSettle();
      expect(find.byType(LibraryScreen), findsNothing);
      expect(find.text('Drama').hitTestable(), findsOneWidget);
    }
    await unmountAndClose(tester, db);
  });

  testWidgets('an imported title takes its page along, with Undo left', (
    tester,
  ) async {
    useScreen(tester, const Size(400, 900));
    useTestFolders();
    final id = await tester.runAsync(
      () => db.writeTxn(
        () => db.mangas.put(testManga(name: 'Import', isLocalArchive: true)),
      ),
    );
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('Library page')),
        GoRoute(
          path: '/title',
          builder: (_, _) => MangaReaderDetail(mangaId: id!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(child: testRouterApp(router)));
    unawaited(router.push('/title'));
    final kept = find.text('In library');
    await pumpUntil(tester, () => kept.evaluate().isNotEmpty);
    await tester.tap(kept);
    final undo = find.text('Undo').hitTestable();
    await pumpUntil(
      tester,
      () => kept.evaluate().isEmpty && undo.evaluate().isNotEmpty,
    );
    expect(find.text('Library page').hitTestable(), findsOneWidget);
    await tester.tap(undo);
    await pumpUntil(tester, () => db.mangas.getSync(id!)?.favorite == true);
    await unmountAndClose(tester, db);
  });

  testWidgets('selecting moves nothing and keeps every way to select', (
    tester,
  ) async {
    await open(tester, const Size(400, 900));
    await pumpUntil(tester, () => find.text('Chapter 2').evaluate().isNotEmpty);
    List<double> places() => [
      for (final text in ['Related', 'Chapter 2', 'Chapter 3'])
        tester.getTopLeft(find.text(text)).dy,
    ];
    final before = places();
    await tester.longPress(find.text('Chapter 2'));
    await tester.pump(const Duration(seconds: 1));
    final selecting = places();
    final one = find.text('1 selected').evaluate().length;
    await tester.tap(find.text('All'));
    await tester.pump(const Duration(seconds: 1));
    final all = find.text('3 selected').evaluate().length;
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    final ways = [
      for (final way in ['Select between', 'Invert selection'])
        find.text(way).evaluate().length,
    ];
    await unmountAndClose(tester, db);
    expect(selecting, before);
    expect([one, all, ...ways], [1, 1, 1, 1]);
  });

  Future<void> download(WidgetTester tester, int id, {bool done = false}) =>
      whilePumping(
        tester,
        () => db.writeTxn(
          () => db.downloads.put(
            Download(
              id: id,
              succeeded: done ? 1 : 0,
              failed: done ? 0 : 1,
              total: 1,
              isDownload: done,
              isStartDownload: done,
            ),
          ),
        ),
      );

  testWidgets('the buttons of a selection keep their places, and Mark previous '
      'takes what the filters hide too', (tester) async {
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    await download(tester, 1, done: true);
    await tester.runAsync(
      () => db.writeTxn(() async {
        await db.chapters.put((await db.chapters.get(1))!..isBookmarked = true);
        await db.settings.put(
          Settings()
            ..chapterFilterBookmarkedList = [
              ChapterFilterBookmarked()
                ..mangaId = 1
                ..type = 1,
            ],
        );
      }),
    );
    await open(tester, const Size(400, 900));
    await pumpUntil(tester, () => find.text('Chapter 3').evaluate().isNotEmpty);
    expect(find.text('Chapter 2'), findsNothing);
    await tester.longPress(find.text('Chapter 3'));
    await tester.pump(const Duration(seconds: 1));
    bool on(String label) =>
        tester
            .widget<InkWell>(
              find.ancestor(
                of: find.text(label),
                matching: find.byType(InkWell),
              ),
            )
            .onTap !=
        null;
    await pumpUntil(tester, () => on('Delete') && !on('Download'));
    await tester.tap(find.text('Mark previous'));
    await pumpUntil(
      tester,
      () => db.chapters.filter().isReadEqualTo(true).countSync() == 2,
    );
    expect(db.chapters.getSync(1)!.isRead, isNot(true));
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    await unmountAndClose(tester, db);
  });

  testWidgets('Mark previous is gray with nothing before to mark', (
    tester,
  ) async {
    await open(tester, const Size(400, 900));
    await pumpUntil(tester, () => find.text('Chapter 3').evaluate().isNotEmpty);
    bool on() =>
        tester
            .widget<InkWell>(
              find.ancestor(
                of: find.text('Mark previous'),
                matching: find.byType(InkWell),
              ),
            )
            .onTap !=
        null;
    await tester.longPress(find.text('Chapter 2'));
    await tester.pump(const Duration(seconds: 1));
    final afterRead = on();
    await tester.tap(find.text('Chapter 3'));
    await tester.pump();
    await tester.tap(find.text('Chapter 2'));
    await tester.pump(const Duration(seconds: 1));
    final afterUnread = on();
    await unmountAndClose(tester, db);
    expect(afterRead, isFalse);
    expect(afterUnread, isTrue);
  });

  testWidgets('a bookmarked page counts its chapter under Saved', (
    tester,
  ) async {
    await tester.runAsync(
      () => db.writeTxn(() async {
        await db.chapters.put(
          (await db.chapters.filter().nameEqualTo('Chapter 2').findFirst())!
            ..annotations = '[{"id":"a","kind":"bookmark"}]',
        );
      }),
    );
    await open(tester, const Size(400, 900));
    final chip = find.textContaining('Saved', skipOffstage: false);
    await pumpUntil(tester, () => find.text('Chapter 2').evaluate().isNotEmpty);
    await tester.ensureVisible(chip);
    await tester.pump();
    final counted = find
        .text('Saved \u00b7 1', skipOffstage: false)
        .evaluate()
        .length;
    final marked = find
        .descendant(
          of: find.byType(ChapterListTileWidget),
          matching: find.byIcon(Symbols.bookmark_rounded),
        )
        .evaluate()
        .length;
    await tester.tap(chip);
    await pumpUntil(tester, () => find.text('Chapter 3').evaluate().isEmpty);
    final kept = find.text('Chapter 2').evaluate().length;
    await unmountAndClose(tester, db);
    expect((counted, marked, kept), (1, 1, 1));
  });

  testWidgets('the download menu counts what it takes, and has what failed and '
      'what is here', (tester) async {
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    await open(tester, const Size(400, 900));
    await pumpUntil(tester, () => find.text('Chapter 2').evaluate().isNotEmpty);
    Finder entry(String label, String detail) => find.descendant(
      of: find.widgetWithText(ShioriMenuEntry, label),
      matching: find.text(detail),
    );
    Future<void> menu() async {
      await tester.tap(find.byType(DownloadQuickMenu));
      await tester.pumpAndSettle();
    }

    await menu();
    expect(entry('Unread', '2'), findsOneWidget);
    expect(entry('All chapters', '3'), findsOneWidget);
    expect(find.text('Retry failed'), findsNothing);
    expect(find.textContaining('On this'), findsNothing);
    await menu();

    await download(tester, 1, done: true);
    await download(tester, 2);
    await pumpUntil(
      tester,
      () => find.textContaining('failed').evaluate().isNotEmpty,
    );
    await menu();
    expect(entry('All chapters', '2'), findsOneWidget);
    expect(entry('Retry failed', '1'), findsOneWidget);
    expect(entry('Cancel all for this title', '1'), findsOneWidget);
    expect(find.textContaining('On this'), findsOneWidget);
    await tester.tap(find.text('Cancel all for this title'));
    await pumpUntil(tester, () => db.downloads.getSync(2) == null);
    expect(db.downloads.getSync(1), isNotNull);
    await tester.pumpAndSettle();
    await unmountAndClose(tester, db);
  });

  testWidgets('a locked chapter says what it takes and leads nowhere', (
    tester,
  ) async {
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    await tester.runAsync(
      () => db.writeTxn(() async {
        for (final row in await db.chapters.where().findAll()) {
          if (row.name == 'Chapter 1') continue;
          await db.chapters.put(
            row
              ..locked = row.name == 'Chapter 2'
                  ? ChapterLock.membership
                  : ChapterLock.purchase,
          );
        }
      }),
    );
    await open(
      tester,
      const Size(400, 900),
      overrides: [
        getDetailProvider.overrideWith(
          (ref, args) => Completer<MManga>().future,
        ),
      ],
    );
    await pumpUntil(tester, () => find.text('Chapter 2').evaluate().isNotEmpty);
    final row = find.widgetWithText(ChapterListTileWidget, 'Chapter 2');
    Finder within(Type type) =>
        find.descendant(of: row, matching: find.byType(type));
    final said = [
      for (final words in ['Membership', 'Buy separately'])
        find.text(words).evaluate().length,
      find.text('Chapter 2 · Membership').evaluate().length,
      within(LockMark).evaluate().length,
    ];
    final taps = tester.widget<InkWell>(within(InkWell).first);
    final reads = tester
        .widget<ShioriButton>(
          find.descendant(
            of: find.byType(ReadActionButton),
            matching: find.byType(ShioriButton),
          ),
        )
        .onPressed;
    await tester.longPress(find.text('Chapter 1'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('All'));
    await tester.pump(const Duration(seconds: 1));
    final selected = find.text('1 selected').evaluate().length;
    await unmountAndClose(tester, db);
    expect(said, [1, 1, 1, 1]);
    expect((taps.onTap, taps.onLongPress, reads), (null, null, null));
    expect(selected, 1);
  });

  testWidgets('deleting every chapter of an imported title asks about its '
      'files, and keeps them unless told', (tester) async {
    late File kept;
    await tester.runAsync(() async {
      useTestFolders();
      await db.writeTxn(() async {
        final manga = (await db.mangas.where().findFirst())!;
        await db.mangas.put(
          manga
            ..source = 'archive'
            ..isLocalArchive = true,
        );
        final home = (await StorageProvider().getDefaultDirectory())!.path;
        kept = File('$home/imports/${manga.id}/1.cbz')
          ..createSync(recursive: true);
        final chapter = (await db.chapters.where().findFirst())!;
        await db.chapters.put(chapter..archivePath = kept.path);
      });
    });
    await open(tester, const Size(400, 900));
    await pumpUntil(tester, () => find.text('Chapter 1').evaluate().isNotEmpty);
    await tester.longPress(find.text('Chapter 1'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('All'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Delete'));
    final files = find.widgetWithText(ShioriSwitchRow, 'Also delete the files');
    await pumpUntil(tester, () => files.evaluate().isNotEmpty);
    final wish = tester.widget<ShioriSwitchRow>(files).value;
    final says = find.text('The files stay.').evaluate().length;
    await tester.tap(
      find.descendant(
        of: find.byType(ShioriDialog),
        matching: find.text('Delete'),
      ),
    );
    await pumpUntil(tester, () => db.mangas.countSync() == 0);
    await tester.pump(const Duration(seconds: 1));
    await unmountAndClose(tester, db);
    expect((wish, says, kept.existsSync()), (false, 0, true));
  });

  testWidgets('a title never loaded shows why, and Retry loads it', (
    tester,
  ) async {
    await tester.runAsync(
      () => db.writeTxn(() async {
        await db.chapters.clear();
        final manga = (await db.mangas.where().findFirst())!;
        await db.mangas.put(
          manga
            ..description = null
            ..genre = [],
        );
      }),
    );
    await withSource(tester, lastUpdate: 0);
    var asked = 0;
    await open(
      tester,
      const Size(400, 900),
      overrides: [
        getDetailProvider.overrideWith((ref, args) async {
          if (++asked == 1) throw Exception('HTTP 503');
          return answer(2);
        }),
      ],
    );
    await pumpUntil(tester, () => find.text('Retry').evaluate().isNotEmpty);
    final webView = find.text('Web view').evaluate().length;
    final count = find.text('0 chapters').evaluate().length;
    final gap =
        tester.getTopLeft(find.byType(ShioriFace)).dy -
        tester.getBottomLeft(find.text('Related')).dy;
    await tester.tap(find.text('Retry'));
    await pumpUntil(tester, () => find.text('Chapter 2').evaluate().isNotEmpty);
    final left = find.text('Retry').evaluate().length;
    await unmountAndClose(tester, db);
    expect((webView, count, left), (1, 0, 0));
    expect(gap, lessThan(60));
  });

  testWidgets('opening a title long unasked looks for new chapters quietly', (
    tester,
  ) async {
    await withSource(tester, lastUpdate: 1);
    final gate = Completer<MManga>();
    await open(
      tester,
      const Size(400, 900),
      overrides: [getDetailProvider.overrideWith((ref, args) => gate.future)],
    );
    await pumpUntil(tester, () => find.text('Chapter 3').evaluate().isNotEmpty);
    final spinners = find.byType(RefreshProgressIndicator).evaluate().length;
    gate.complete(answer(4));
    await pumpUntil(tester, () => find.text('Chapter 4').evaluate().isNotEmpty);
    await unmountAndClose(tester, db);
    expect(spinners, 0);
  });

  testWidgets('a quiet look that fails is one line, whose Retry ends it', (
    tester,
  ) async {
    await withSource(tester, lastUpdate: 1);
    var asked = 0;
    await open(
      tester,
      const Size(400, 900),
      overrides: [
        getDetailProvider.overrideWith((ref, args) async {
          if (++asked == 1) throw Exception('HTTP 503');
          return answer(3);
        }),
      ],
    );
    final line = find.text("Demo isn't answering");
    await pumpUntil(tester, () => line.evaluate().isNotEmpty);
    final said = [
      for (final text in ['Retry', 'HTTP 503'])
        find.textContaining(text).evaluate().length,
      find.text('Chapter 3').evaluate().length,
    ];
    final listed = db.settings.getSync(227)!.updateErrorsList;
    await tester.tap(line);
    await tester.pumpAndSettle();
    final ways = [
      for (final way in ['Retry', 'Change source'])
        tester.getTopLeft(find.text(way)).dy,
    ];
    await tester.tap(find.text('Retry'));
    await pumpUntil(tester, () => line.evaluate().isEmpty);
    await unmountAndClose(tester, db);
    expect(said, [0, 0, 1]);
    expect(listed, isNull);
    expect(ways, orderedEquals([...ways]..sort()));
  });

  const long = 'That Time I Got Reincarnated as a Slime Again';
  for (final (name, status, scale, isFree) in [
    ('Series', Status.ongoing, 1.0, true),
    ('Series', Status.completed, 1.0, true),
    (long, Status.ongoing, 1.0, true),
    (long, Status.ongoing, 1.6, false),
    (long, Status.completed, 1.3, false),
  ]) {
    testWidgets('its line moves nothing: $name, ${status.name}, $scale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await withSource(tester, lastUpdate: 1);
      await tester.runAsync(
        () => db.writeTxn(() async {
          final manga = (await db.mangas.where().findFirst())!;
          await db.mangas.put(
            manga
              ..name = name
              ..status = status,
          );
        }),
      );
      final gate = Completer<MManga>();
      await open(
        tester,
        const Size(400, 900),
        overrides: [getDetailProvider.overrideWith((ref, args) => gate.future)],
      );
      await tester.pump(const Duration(seconds: 1));
      final state = find.textContaining('Demo (EN)');
      List<double> places() => [
        for (final found in [
          find.text(name),
          find.text('Author'),
          state,
          find.textContaining('Continue'),
          find.text('In library'),
          find.text('Drama'),
        ])
          tester.getTopLeft(found.last).dy,
      ];
      final before = places();
      gate.completeError(Exception('HTTP 503'));
      final line = find.text("Demo isn't answering");
      await pumpUntil(tester, () => line.evaluate().isNotEmpty);
      final with_ = places();
      final place = tester.getRect(find.byType(SourceTroubleLine));
      final from = tester.getRect(state);
      final button = tester.getTopLeft(find.byType(ReadActionButton)).dy;
      final isStateShown = state.hitTestable().evaluate().isNotEmpty;
      await tester.tap(line);
      await tester.pumpAndSettle();
      final ways = find.text('Retry').evaluate().length;
      await unmountAndClose(tester, db);
      expect(with_, before);
      expect(isStateShown, isFree);
      expect(place.top, isFree ? from.bottom : from.top);
      expect(place.bottom, lessThan(button + ShioriSpace.s8));
      expect(ways, 1);
    });
  }

  testWidgets('on a TV only what stands under its line steps down', (
    tester,
  ) async {
    debugIsTvOverride = true;
    addTearDown(() => debugIsTvOverride = null);
    await withSource(tester, lastUpdate: 1);
    await tester.runAsync(
      () => db.writeTxn(() async {
        final manga = (await db.mangas.where().findFirst())!;
        await db.mangas.put(manga..itemType = ItemType.anime);
        final source = (await db.sources.get(1))!;
        await db.sources.put(source..itemType = ItemType.anime);
      }),
    );
    useScreen(tester, const Size(1280, 720));
    final manga = await tester.runAsync(() => db.mangas.where().findFirst());
    final gate = Completer<MManga>();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [getDetailProvider.overrideWith((ref, args) => gate.future)],
        child: testApp(MangaReaderDetail(mangaId: manga!.id!)),
      ),
    );
    final play = find.textContaining('Continue');
    await pumpUntil(tester, () => play.evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    final state = find.textContaining('Author');
    List<double> places() => [
      for (final found in [
        find.text('Series'),
        state,
        find.text('A description.'),
        play,
        find.text('In library'),
        find.text('Chapter 3'),
      ])
        tester.getTopLeft(found.last).dy,
    ];
    final before = places();
    gate.completeError(Exception('HTTP 503'));
    final line = find.byType(SourceTroubleLine);
    await pumpUntil(tester, () => line.evaluate().isNotEmpty);
    final with_ = places();
    final gaps = [
      tester.getTopLeft(line).dy - tester.getBottomLeft(state).dy,
      tester.getTopLeft(find.text('Drama')).dy - tester.getBottomLeft(line).dy,
    ];
    await unmountAndClose(tester, db);
    expect(with_, before);
    expect(gaps, everyElement(greaterThan(0)));
  });

  testWidgets('chapters its source dropped are offered as the page opens, and '
      'go with Undo', (tester) async {
    final now = DateTime.now();
    await withSource(tester, lastUpdate: now.millisecondsSinceEpoch);
    await tester.runAsync(
      () => db.writeTxn(() async {
        for (final chapter in await db.chapters.where().findAll()) {
          final number = chapter.name!.split(' ').last;
          chapter
            ..url = '/series/$number'
            ..place = int.parse(number);
          if (number == '3') {
            chapter.unlistedSince = now
                .subtract(const Duration(days: 2))
                .millisecondsSinceEpoch;
          }
          await db.chapters.put(chapter);
        }
      }),
    );
    final gate = Completer<MManga>();
    final overrides = [
      getDetailProvider.overrideWith((ref, args) => gate.future),
    ];
    bool isGone() =>
        db.chapters.filter().isUnlistedEqualTo(true).isNotEmptySync();
    final line = find.text('1 chapter no longer at Demo');
    final last = find.text('Chapter 3');
    await open(tester, const Size(400, 900), overrides: overrides);
    await pumpUntil(tester, () => last.evaluate().isNotEmpty);
    final place = tester.getTopLeft(last).dy;
    gate.complete(answer(2));
    await pumpUntil(tester, isGone, what: 'the quiet look');
    await pumpFrames(tester, 5);
    final came = (line.evaluate().length, tester.getTopLeft(last).dy);

    await tester.pumpWidget(const SizedBox());
    await open(tester, const Size(400, 900), overrides: overrides);
    await pumpUntil(tester, () => last.evaluate().isNotEmpty);
    final offered = line.evaluate().length;
    await tester.tap(line);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove 1 chapter'));
    await pumpUntil(tester, () => last.evaluate().isEmpty);
    final left = (line.evaluate().length, db.chapters.countSync());
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Undo'));
    await pumpUntil(tester, () => line.evaluate().isNotEmpty);
    final back = last.evaluate().length;
    await tester.pump(const Duration(minutes: 1));
    final under = tester.getTopLeft(last).dy;
    await whilePumping(
      tester,
      () => db.writeTxn(() async {
        for (final chapter in await db.chapters.where().findAll()) {
          await db.chapters.put(chapter..isUnlisted = null);
        }
        await db.mangas.put((await db.mangas.where().findFirst())!);
      }),
    );
    final again = find.text('1 chapter back at Demo');
    await pumpUntil(tester, () => again.evaluate().isNotEmpty);
    final stays = tester.getTopLeft(last).dy;
    await unmountAndClose(tester, db);
    expect(came, (0, place));
    expect((offered, left, back), (1, (0, 2), 1));
    expect(stays, under);
  });

  testWidgets('a TV\'s remote reaches what is wrong from the first action', (
    tester,
  ) async {
    debugIsTvOverride = true;
    addTearDown(() => debugIsTvOverride = null);
    await withSource(tester, lastUpdate: 1);
    await tester.runAsync(
      () => db.writeTxn(() async {
        final source = (await db.sources.get(1))!;
        await db.sources.put(source..itemType = ItemType.anime);
        final manga = (await db.mangas.where().findFirst())!;
        await db.mangas.put(manga..itemType = ItemType.anime);
        await db.settings.put(
          (await db.settings.get(227))!..webEpisodeInfo = false,
        );
      }),
    );
    useScreen(tester, const Size(1280, 720));
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          getDetailProvider.overrideWith(
            (ref, args) async => throw Exception('HTTP 503'),
          ),
        ],
        child: testApp(const MangaReaderDetail(mangaId: 1)),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text("Demo isn't answering").evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final ways = find.text('Retry').evaluate().length;
    await unmountAndClose(tester, db);
    expect(ways, 1);
  });

  testWidgets('what an update could not load is looked for again on opening', (
    tester,
  ) async {
    await withSource(tester, lastUpdate: DateTime.now().millisecondsSinceEpoch);
    await tester.runAsync(
      () => db.writeTxn(() async {
        await db.settings.put(
          (await db.settings.get(227))!
            ..updateErrorsList = [
              UpdateError(
                mangaId: (await db.mangas.where().findFirst())!.id!,
                problem: SourceProblem.pageMissing.name,
                at: 1,
              ),
            ],
        );
      }),
    );
    final gate = Completer<MManga>();
    await open(
      tester,
      const Size(400, 900),
      overrides: [getDetailProvider.overrideWith((ref, args) => gate.future)],
    );
    final line = find.text('Demo no longer has this title');
    final before = line.evaluate().length;
    gate.complete(answer(3));
    await pumpUntil(tester, () => line.evaluate().isEmpty);
    final failed = db.settings.getSync(227)!.updateErrorsList;
    await unmountAndClose(tester, db);
    expect(before, 1);
    expect(failed, isEmpty);
  });

  testWidgets('a look that fails without a connection blames no source', (
    tester,
  ) async {
    mockConnectivity(tester.binding.defaultBinaryMessenger, () => ['none']);
    await withSource(tester, lastUpdate: 1);
    var asked = 0;
    await open(
      tester,
      const Size(400, 900),
      overrides: [
        getDetailProvider.overrideWith((ref, args) async {
          asked++;
          throw Exception('Failed host lookup');
        }),
      ],
    );
    await pumpUntil(tester, () => asked > 0);
    await tester.pump(const Duration(seconds: 1));
    final said = find.textContaining("isn't answering").evaluate().length;
    await unmountAndClose(tester, db);
    expect(said, 0);
  });

  testWidgets('past its site\'s check a title loads by itself', (tester) async {
    addTearDown(siteChecks.forget);
    await withSource(tester, lastUpdate: 1);
    const check = 'https://demo.test/series';
    var asked = 0;
    await open(
      tester,
      const Size(400, 900),
      overrides: [
        getDetailProvider.overrideWith((ref, args) async {
          if (++asked > 1) return answer(4);
          siteChecks.met(check);
          throw SourceFailure(
            'HTTP 403',
            SourceProblem.browserCheck,
            check: check,
          );
        }),
      ],
    );
    final line = find.text("Demo wants to know you're human");
    await pumpUntil(tester, () => line.evaluate().isNotEmpty);
    await tester.tap(line);
    await tester.pumpAndSettle();
    final first = find.text('Open the check').evaluate().length;
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    siteChecks.pass(check);
    await pumpUntil(tester, () => find.text('Chapter 4').evaluate().isNotEmpty);
    final left = line.evaluate().length;
    await unmountAndClose(tester, db);
    expect((first, asked, left), (1, 2, 0));
  }, variant: onIPhone);

  testWidgets('chapters arriving above the list leave its top row in place', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final manga = (await db.mangas.where().findFirst())!;
      final settings = (await db.settings.get(227))!
        ..defaultMangaChapterSort = SortChapter(reverse: false);
      await db.writeTxn(() async {
        await db.settings.put(settings);
        final first = await db.chapters
            .filter()
            .nameEqualTo('Chapter 1')
            .findFirst();
        await db.chapters.put(first!..isRead = false);
        for (var i = 4; i <= 60; i++) {
          final chapter = Chapter(mangaId: manga.id, name: 'Chapter $i')
            ..place = i;
          await db.chapters.put(chapter);
          chapter.manga.value = manga;
          await chapter.manga.save();
        }
      });
    });
    await open(tester, const Size(400, 900));
    await pumpUntil(
      tester,
      () => find.text('Chapter 60').evaluate().isNotEmpty,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
    await tester.pumpAndSettle();
    final list = tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    final scrolled = list.controller!.offset;
    String? topRow() => tester
        .widgetList<ChapterListTileWidget>(find.byType(ChapterListTileWidget))
        .where(
          (row) =>
              tester.getBottomLeft(find.byWidget(row)).dy >
              tester.getTopLeft(find.byType(CustomScrollView)).dy,
        )
        .firstOrNull
        ?.chapter
        .name;
    final before = topRow();
    final place = tester.getTopLeft(find.text(before!)).dy;
    await whilePumping(
      tester,
      () => db.writeTxn(() async {
        final manga = (await db.mangas.where().findFirst())!;
        for (var i = 61; i <= 65; i++) {
          final chapter = Chapter(mangaId: manga.id, name: 'Chapter $i')
            ..place = i;
          await db.chapters.put(chapter);
          chapter.manga.value = manga;
          await chapter.manga.save();
        }
      }),
    );
    await pumpFrames(tester, 20, step: const Duration(milliseconds: 50));
    final after = topRow();
    final moved = tester.getTopLeft(find.text(before)).dy - place;
    await unmountAndClose(tester, db);
    expect(scrolled, greaterThan(500));
    expect(after, before);
    expect(moved, closeTo(0, 0.5));
  });

  testWidgets('a picture that could not be had is asked for again once the '
      'network is back', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    mockConnectivity(messenger);
    final container = ProviderContainer();
    container.listen(missingPicturesProvider, (_, _) {});
    final picture = _NoPicture();
    var looks = 0;
    Future<void> look() async {
      await tester.pumpWidget(
        Image(
          key: ValueKey(looks++),
          image: picture,
          errorBuilder: (_, _, _) => const SizedBox(),
        ),
      );
      await tester.pump();
    }

    await look();
    await look();
    expect(picture.asked, 1, reason: 'a failure is remembered');
    container.read(missingPicturesProvider.notifier).add(picture);
    await tester.pump();
    expect(container.read(missingPicturesProvider), hasLength(1));
    Future<void> tell(String link) => messenger.handlePlatformMessage(
      'dev.fluttercommunity.plus/connectivity_status',
      const StandardMethodCodec().encodeSuccessEnvelope([link]),
      (_) {},
    );
    await tell('none');
    expect(container.read(missingPicturesProvider), hasLength(1));
    await tell('wifi');
    await tester.pump();
    expect(container.read(missingPicturesProvider), isEmpty);
    await look();
    expect(picture.asked, 2);
    container.dispose();
  });

  testWidgets('an episode without a picture has the bar of a chapter, and its '
      'number before the name', (tester) async {
    late int id;
    await tester.runAsync(() async {
      final manga = (await db.mangas.where().findFirst())!;
      await db.writeTxn(() async {
        await db.mangas.put(
          manga
            ..name = '仙途'
            ..itemType = ItemType.anime,
        );
        await db.chapters.where().deleteAll();
        final chapter = Chapter(
          mangaId: manga.id,
          name: '202',
          lastPageRead: '600000',
          duration: '1080000',
          scanlator:
              'A group whose name is far too long for one line of a phone',
        );
        id = await db.chapters.put(chapter);
        chapter.manga.value = manga;
        await chapter.manga.save();
      });
    });
    final manga = (await tester.runAsync(() => db.mangas.where().findFirst()))!;
    final facts = StateProvider<ChapterFacts>(
      (ref) => (bangumi: const {}, filler: const {}),
    );
    await open(
      tester,
      const Size(390, 900),
      overrides: [
        chapterFactsProvider(manga.id!).overrideWith((ref) => ref.watch(facts)),
      ],
    );
    await pumpUntil(
      tester,
      () => find.byType(ChapterListTileWidget).evaluate().isNotEmpty,
    );
    const name = '慕兰之战26，一个长得放不下的标题，一个长得放不下的标题';
    ProviderScope.containerOf(
      tester.element(find.byType(ChapterListTileWidget)),
    ).read(facts.notifier).state = (
      bangumi: {id: (day: DateTime(2025, 11, 29), name: name)},
      filler: {id},
    );
    await tester.pump();

    final row = find.byType(ChapterListTileWidget);
    int inRow(String text) => find
        .descendant(of: row, matching: find.textContaining(text))
        .evaluate()
        .length;
    final pictures = find.byType(EpisodePicture).evaluate().length;
    final said = [
      inRow('Episode 202'),
      inRow('202 · 慕兰之战26'),
      find
          .textContaining(RegExp(r'^\W*Filler\s+8 min left · 11/29/2025'))
          .evaluate()
          .length,
    ];
    await unmountAndClose(tester, db);
    expect(said, [0, 1, 1]);
    expect(pictures, 0);
  });

  Future<void> many(WidgetTester tester, {List<int> missing = const []}) =>
      tester.runAsync(() async {
        final manga = (await db.mangas.where().findFirst())!;
        await db.writeTxn(() async {
          final first = await db.chapters
              .filter()
              .nameEqualTo('Chapter 1')
              .findFirst();
          await db.chapters.put(first!..isRead = false);
          for (var i = 4; i <= 250; i++) {
            if (missing.contains(i)) continue;
            final chapter = Chapter(mangaId: manga.id, name: 'Chapter $i');
            await db.chapters.put(chapter);
            chapter.manga.value = manga;
            await chapter.manga.save();
          }
        });
      });

  testWidgets('scrolled up, the count and the filters are back over the list, '
      'and a part picked there starts under them', (tester) async {
    await many(tester);
    await open(tester, const Size(400, 900));
    await pumpUntil(tester, () => find.text('1–100').evaluate().isNotEmpty);
    int heads() => find.byType(ChapterCountHeader).evaluate().length;
    Future<void> drag(double by) async {
      await tester.dragFrom(const Offset(200, 500), Offset(0, by));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    for (var i = 0; i < 6; i++) {
      await drag(-400);
    }
    final down = heads();
    await drag(120);
    final up = heads();
    final head = find.byType(ChapterCountHeader);
    final marked = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .toList()
        .indexWhere((chip) => chip.selected);
    await tester.tap(find.text('201–250'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final row = tester.getTopLeft(find.text('Chapter 201')).dy;
    final under = tester.getBottomLeft(find.text('201–250')).dy;
    final there = tester.getTopLeft(head).dy;
    await drag(-60);
    final downAgain = heads();
    final place = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView).first)
        .controller!;
    for (var i = 0; i < 40 && place.offset > 0; i++) {
      await drag(900);
    }
    final atTop = heads();
    await unmountAndClose(tester, db);
    expect((down, up, downAgain, atTop), (0, 1, 0, 1));
    expect(marked, 0);
    expect(there, lessThan(120));
    expect(row, inInclusiveRange(under, under + 40));
  });

  testWidgets('a number that is hidden or missing is said, and Clear filters '
      'leads there', (tester) async {
    await many(tester, missing: [20, 21]);
    await tester.runAsync(
      () => db.writeTxn(() async {
        final tenth = (await db.chapters
            .filter()
            .nameEqualTo('Chapter 10')
            .findFirst())!;
        await db.chapters.put(tenth..isRead = true);
      }),
    );
    await open(tester, const Size(400, 900));
    await pumpUntil(
      tester,
      () => find.text('248 chapters').evaluate().isNotEmpty,
    );
    Future<void> goTo(String number) async {
      await tester.longPress(find.byIcon(Symbols.tag_rounded));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), number);
      await tester.pump();
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
    }

    final counted = find.text('248 chapters').evaluate().length;
    final gone = find.text('\u00b7 2 missing').evaluate().length;
    await tester.tap(find.textContaining('Unread \u00b7'));
    await tester.pumpAndSettle();
    await goTo('10');
    final hidden = find
        .text('Chapter 10 is hidden by the filters')
        .evaluate()
        .length;
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    final shown = find.text('Chapter 10').hitTestable().evaluate().length;
    await tester.dragFrom(const Offset(200, 500), const Offset(0, 60));
    await tester.pumpAndSettle();
    await goTo('20');
    final missing = find
        .text('Chapter 20 is not in the list. This is the closest one.')
        .evaluate()
        .length;
    final line = find.text('20, 21 missing').evaluate().length;
    final nearest = find.text('Chapter 19').hitTestable().evaluate().length;
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    await unmountAndClose(tester, db);
    expect((counted, gone, hidden, shown), (1, 1, 1, 1));
    expect((missing, line, nearest), (1, 1, 1));
  });

  testWidgets('a long list jumps to the part picked, as it is ordered', (
    tester,
  ) async {
    await many(tester);
    await open(tester, const Size(400, 900));
    await pumpUntil(tester, () => find.text('1–100').evaluate().isNotEmpty);
    expect(find.text('101–200'), findsOneWidget);
    await tester.tap(find.text('101–200'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final shown = find.text('Chapter 101');
    final there = shown.evaluate().isNotEmpty;
    final top = there ? tester.getTopLeft(shown).dy : null;
    // Unmount before expect, or a failure hangs the database close
    await unmountAndClose(tester, db);
    expect(there, isTrue);
    expect(top, lessThan(200));
  });

  testWidgets("a tap on the iPhone's clock goes back to the top", (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(top: 47);
    await open(tester, const Size(400, 500));
    final list = find.byType(CustomScrollView).first;
    final place = tester.widget<CustomScrollView>(list).controller!;
    await tester.drag(list, const Offset(0, -300));
    await tester.pump(const Duration(seconds: 1));
    final scrolled = place.offset;

    await tapStatusBar(tester);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final afterTap = place.offset;
    // Unmount before expect, or a failure hangs the database close
    await unmountAndClose(tester, db);
    expect(scrolled, greaterThan(100));
    expect(afterTap, 0);
  });
}

class _NoPicture extends ImageProvider<_NoPicture> {
  int asked = 0;

  @override
  Future<_NoPicture> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_NoPicture key, ImageDecoderCallback decode) {
    asked++;
    return OneFrameImageStreamCompleter(Future.error('no picture'));
  }
}
