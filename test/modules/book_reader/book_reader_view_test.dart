import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/javascript/js_errors.dart';
import 'package:mangayomi/models/book_annotation.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/reader_common/word_place.dart';
import 'package:mangayomi/modules/book_reader/book_reader_view.dart';
import 'package:mangayomi/modules/widgets/locked_row.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/pump_until.dart';
import 'reader_harness.dart';

void main() {
  useReader();

  final paid = SourceFailure(
    ExtensionError(
      sourceName: '起点中文网',
      whileDoing: 'loading content',
      reported: 'Error: 这是起点的付费章节',
    ),
    SourceProblem.extension,
  );

  journey('a refused chapter is told of over the page, which stays', (
    tester,
  ) async {
    refuses[3] = paid;
    final page = await openAndShow(tester, 2);
    page.show(1, 0.8, 'page');
    await settle(tester);
    expect(await page.send('section', {'index': 1}), contains('First'));
    expect(await page.send('section', {'index': 2}), isNull);
    expect(find.byType(ShioriToastCard), findsNothing);

    page
      ..send('refused', {'index': 2})
      ..send('refused', {'index': 2});
    await settle(tester);
    expect(find.widgetWithText(ShioriToastCard, '这是起点的付费章节'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(page.calls.map((c) => c.$1), isNot(contains('askAgain')));

    refuses[3] = 'SocketException: Connection refused';
    expect(await page.send('section', {'index': 2}), isNull);
    page.send('refused', {'index': 2});
    await settle(tester);
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(page.calls.last.$1, 'askAgain');
    expect(page.calls.last.$2, [2]);

    await close(tester);
    expect(
      (cfiOf(2), stored(3).isRead, history()),
      ('epubcfi(/4/2:80)', false, 2),
    );
  });

  journey('a jump to a refused chapter leaves no way back', (tester) async {
    refuses[3] = paid;
    final page = await openAndShow(tester, 1);
    page.show(0, 0.2, 'page');
    await settle(tester);
    final reader = tester.state<BookReaderState>(find.byType(BookReaderView));
    unawaited(
      reader.goToAnnotation(
        BookAnnotation(
          id: 'a',
          kind: 'highlight',
          cfi: 'epubcfi(/4/2:20)',
          text: 'Once',
          created: 1,
          updated: 1,
        ),
        2,
      ),
    );
    await settle(tester);
    expect(find.text('Back'), findsOneWidget);
    refuses[3] = 'SocketException: Connection refused';
    expect(await page.send('section', {'index': 2}), isNull);
    page.send('refused', {'index': 2});
    await settle(tester);
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(page.calls.last.$1, 'goToStored');
    expect(page.calls.last.$2, ['epubcfi(/4/2:20)', 2, 'a']);
    expect(find.text('Back'), findsOneWidget);
    page.send('refused', {'index': 2});
    await settle(tester);
    expect(find.text('Back'), findsNothing);
    page.show(0, 0.4, 'page');
    await settle(tester);
    expect(cfiOf(1), 'epubcfi(/4/1:40)');
  });

  journey('a book opened at a refused chapter says why in its place', (
    tester,
  ) async {
    refuses[2] = paid;
    final page = await open(tester, 2);
    page.send('ready');
    await settle(tester);
    expect(await page.send('section', {'index': 1}), isNull);
    page
      ..send('refused', {'index': 1})
      ..send('failed', {'message': 'refused'});
    await settle(tester);
    expect(find.byType(ShioriDialog), findsNothing);
    expect(find.text('这是起点的付费章节'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  journey('a chapter only opened keeps the place it has', (tester) async {
    final page = await open(tester, 2);
    page.send('ready');
    await settle(tester);
    expect(page.calls.single.$1, 'open');
    expect((page.calls.single.$2.single as Map)['position'], {
      'cfi': 'epubcfi(/4/2:70)',
      'index': 1,
    });
    page
      ..send('opened', opened)
      ..show(1, 0.7, 'navigation');
    await settle(tester);
    await close(tester);
    expect(cfiOf(2), 'epubcfi(/4/2:70)');
    expect([
      for (var i = 1; i <= 3; i++) stored(i).isRead,
    ], everyElement(false));
    expect(cfiOf(3), isNull);
    expect(history(), 2, reason: 'the one asked for');
  });

  journey('a finger on the page\'s menu is the app\'s, which tells the page', (
    tester,
  ) async {
    final page = await openAndShow(tester, 1);
    Future<List<String>> told(Future<void> Function() touch) async {
      page.calls.clear();
      await touch();
      return [
        for (final (name, args) in page.calls)
          if (name == 'menuFinger') args.join(' '),
      ];
    }

    expect(await told(() => tester.tapAt(const Offset(120, 300))), isEmpty);
    page.send('menuAt', {
      'at': [100, 280, 200, 44],
    });
    await tester.pump();
    expect(await told(() => tester.tapAt(const Offset(120, 300))), [
      'down 120.0 300.0',
      'lifted 120.0 300.0',
    ]);
    expect(
      await told(() async {
        final first = await tester.startGesture(const Offset(120, 300));
        final second = await tester.startGesture(const Offset(150, 300));
        await second.up();
        page.send('menuAt', const {});
        await tester.pump();
        await first.moveTo(const Offset(120, 400));
        await first.cancel();
      }),
      ['down 120.0 300.0', 'moved 120.0 400.0', 'cancelled 120.0 400.0'],
    );
    expect(await told(() => tester.tapAt(const Offset(120, 300))), isEmpty);
  });

  journey('its last screen finishes a chapter, unless turned back to', (
    tester,
  ) async {
    final page = await openAndShow(tester, 2);
    page.show(0, 0.9, 'page', end: true);
    await settle(tester);
    expect((stored(1).isRead, cfiOf(1)), (false, 'epubcfi(/4/1:90)'));
    page.show(1, 0.5, 'page');
    await settle(tester);
    expect((stored(2).isRead, cfiOf(2)), (false, 'epubcfi(/4/2:50)'));
    page.show(1, 0.9, 'page', end: true);
    await settle(tester);
    expect((stored(2).isRead, cfiOf(2)), (true, null));
    page.show(2, 0, 'page', end: true);
    await settle(tester);
    await close(tester);
    expect((stored(3).isRead, cfiOf(3)), (true, null));
    expect(history(), 3);
  });

  journey('a finished chapter is read again once past its first screen, and '
      'finishing it starts it over', (tester) async {
    final page = await openAndShow(tester, 1);
    final read = stored(1)
      ..isRead = true
      ..lastPageRead = '1';
    await whilePumping(tester, () => db.writeTxn(() => db.chapters.put(read)));
    page.show(0, 0, 'page');
    await settle(tester);
    expect(stored(1).lastPageRead, '1');
    page.show(0, 0.5, 'page');
    await settle(tester);
    expect((stored(1).isRead, stored(1).lastPageRead), (true, '0.5'));
    page.show(0, 0.9, 'page', end: true);
    await settle(tester);
    expect((stored(1).lastPageRead, cfiOf(1)), ('1', null));
  });

  journey('a turn under the curl let go of is not read', (tester) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFFFFFFFF), BlendMode.src);
      final image = await recorder.endRecording().toImage(4, 8);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      curlPicture = png!.buffer.asUint8List();
    });
    final page = await openAndShow(
      tester,
      2,
      options:
          '{"pageTurn":"curl",'
          '"webView":"paged"}',
    );
    void curl(String phase, double x) => page.send('curl', {
      'phase': phase,
      'x': x,
      'y': 300,
      'forward': false,
      'rtl': false,
      'v': 0,
    });
    // Pictures arrive in real time and each frame is slow here
    Future<void> turned(int times) async {
      await pumpUntil(
        tester,
        () => page.turns.length >= times,
        what: 'turn $times',
        step: const Duration(milliseconds: 100),
      );
      await settle(tester);
    }

    curl('start', 20);
    curl('move', 60);
    await turned(1);
    curl('end', 60);
    await turned(2);
    expect(page.turns, [(false, true), (true, true)]);
    expect((stored(1).isRead, stored(2).isRead, history()), (false, false, 2));
    expect(cfiOf(1), isNull);
    curl('start', 20);
    curl('move', 500);
    await settle(tester);
    curl('end', 500);
    await turned(3);
    await close(tester);
    expect(cfiOf(1), 'epubcfi(/4/1:90)');
  });

  journey('at the end it offers a chapter that came meanwhile', (tester) async {
    final page = await openAndShow(tester, 3);
    await whilePumping(
      tester,
      () => db.writeTxn(() async {
        final row = Chapter(mangaId: 1, name: 'Chapter 4', url: '/4')..id = 4;
        await db.chapters.put(row);
        row.manga.value = await db.mangas.get(1);
        await row.manga.save();
      }),
    );
    page.send('end');
    await settle(tester);
    platform.page = null;
    await tester.tap(find.textContaining('Chapter 4'));
    await settle(tester);
    platform.page!.send('ready');
    await settle(tester);
    final (name, args) = platform.page!.calls.single;
    expect(name, 'open');
    expect((args.single as Map)['position'], {'section': '3'});
  });

  journey('a locked chapter is grey in the contents, and the book ends before '
      'it', (tester) async {
    final page = await openAndShow(
      tester,
      2,
      prepare: () => db.writeTxn(
        () async => db.chapters.put(
          (await db.chapters.get(3))!..locked = ChapterLock.purchase,
        ),
      ),
    );
    final sections = (page.calls.first.$2.single as Map)['sections'];
    expect([for (final s in sections as List) s['locked']], [null, null, true]);

    page.show(1, 0.5, 'page');
    await settle(tester);
    page.send('end');
    await settle(tester);
    expect(find.text('The next chapter is locked'), findsOneWidget);
    expect(find.text('Chapter 3 · Buy separately'), findsOneWidget);
    expect(stored(2).isRead, isTrue);
    await tester.tap(find.text('Close'));
    await settle(tester);

    page.send('chrome');
    await settle(tester);
    await tester.tap(find.byTooltip('Contents'));
    await settle(tester);
    ListTile row(String name) =>
        tester.widget(find.widgetWithText(ListTile, name));
    expect(row('Chapter 1').onTap, isNotNull);
    expect(row('Chapter 3').onTap, isNull);
    expect(find.byType(LockMark), findsOneWidget);
    expect(find.text('Buy separately'), findsOneWidget);
  });

  journey('a phone turned while the book loads has it laid out for that', (
    tester,
  ) async {
    final page = await open(tester, 1);
    page.send('ready');
    await settle(tester);
    tester.view.viewPadding = const FakeViewPadding(left: 141, right: 141);
    addTearDown(tester.view.reset);
    await settle(tester);
    expect([for (final (name, _) in page.calls) name], ['open']);
    page.send('opened', opened);
    await settle(tester);
    expect(page.calls.last.$1, 'setOptions', reason: '${page.calls}');
  });

  journey('a page that died loads again, given up only before the reader', (
    tester,
  ) async {
    final page = await openAndShow(tester, 1);
    final app = tester.binding;
    app
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    page.die();
    await tester.pump(const Duration(minutes: 5));
    final failure = find.text('Retry');
    // A reload does nothing before the page has arrived, so load by address
    expect(page.loads, [page.view.initialUrlRequest!.url]);
    expect(failure, findsNothing);
    app
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 29));
    expect(failure, findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(failure, findsOne);
  });

  journey('glanced at after the app was away, nothing is dated anew', (
    tester,
  ) async {
    final page = await openAndShow(tester, 1);
    page.show(0, 0.5, 'page');
    await settle(tester);
    Future<void> away() async {
      const states = [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ];
      states.forEach(tester.binding.handleAppLifecycleStateChanged);
      await settle(tester);
      for (final state in [
        ...states.reversed.skip(1),
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await settle(tester);
    }

    (int?, String?) dates() => (
      db.chapters.getSync(1)!.updatedAt,
      historyRepository.findFirstByMangaId(1)!.date,
    );
    await away();
    final left = dates();
    await away();
    expect(dates(), left);

    page.show(0, 0.6, 'page');
    await settle(tester);
    await away();
    expect(dates().$1, greaterThan(left.$1!));
  });

  journey('a highlight looked at moves the place only once it is read on', (
    tester,
  ) async {
    final page = await openAndShow(tester, 2);
    page.show(1, 0.5, 'page');
    await settle(tester);
    Future<void> lookBack() async {
      unawaited(
        reader(tester).goToAnnotation(
          BookAnnotation(
            id: 'a',
            kind: 'highlight',
            cfi: 'epubcfi(/4/1:20)',
            text: 'Once',
            created: 1,
            updated: 1,
          ),
          0,
        ),
      );
      await settle(tester);
      page.show(0, 0.2, 'navigation');
      await settle(tester);
      page.show(0, 0.3, 'page');
      page.show(0, 0.4, 'page');
      await settle(tester);
    }

    await lookBack();
    expect((cfiOf(1), cfiOf(2), history()), (null, 'epubcfi(/4/2:50)', 2));
    await tester.tap(find.text('Back'));
    await settle(tester);
    expect(page.calls.last.$1, 'goTo');
    page.show(1, 0.5, 'navigation');
    await settle(tester);
    page.show(1, 0.6, 'page');
    await settle(tester);
    expect((cfiOf(1), cfiOf(2), history()), (null, 'epubcfi(/4/2:60)', 2));

    await lookBack();
    page.show(0, 0.5, 'page');
    await settle(tester);
    expect((cfiOf(1), history()), ('epubcfi(/4/1:50)', 1));
    expect(find.text('Back'), findsNothing);
  });

  journey('a chapter the filters leave out keeps its marks in the list, and '
      'opens there', (tester) async {
    await openAndShow(
      tester,
      2,
      prepare: () => db.writeTxn(() async {
        final settings = (await db.settings.get(227))!
          ..chapterFilterUnreadList = [
            ChapterFilterUnread(mangaId: 1, type: 1),
          ];
        await db.settings.put(settings);
        final read = (await db.chapters.get(1))!
          ..isRead = true
          ..annotations = jsonEncode([
            {'id': 'a', 'cfi': 'epubcfi(/4/1:40)', 'text': 'Kept words'},
          ]);
        await db.chapters.put(read);
      }),
    );
    platform.page!.send('chrome');
    await settle(tester);
    await tester.tap(find.byTooltip('Contents'));
    await settle(tester);
    await tester.tap(find.text('Marks'));
    await settle(tester);
    expect(find.text('Kept words'), findsOneWidget);
    platform.page = null;
    await tester.tap(find.text('Kept words'));
    await settle(tester);
    platform.page!.send('ready');
    await settle(tester);
    final sent = platform.page!.calls.firstWhere((c) => c.$1 == 'open').$2;
    expect((sent.single as Map)['position'], {
      'cfi': 'epubcfi(/4/1:40)',
      'index': 0,
      'mark': true,
    });
  });

  journey('a number typed in Search is the chapter called so, not the row', (
    tester,
  ) async {
    await openAndShow(
      tester,
      2,
      prepare: () => db.writeTxn(() async {
        final names = {1: 'Prologue', 2: 'Chapter 1', 3: 'Chapter 2'};
        for (final MapEntry(:key, :value) in names.entries) {
          await db.chapters.put((await db.chapters.get(key))!..name = value);
        }
      }),
    );
    platform.page!.send('chrome');
    await settle(tester);
    expect(find.text('Ch. 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Contents'));
    await settle(tester);
    await tester.tap(find.text('Search'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), '2');
    await settle(tester);
    await tester.tap(find.text('Go to chapter 2'));
    await settle(tester);
    final jump = platform.page!.calls.lastWhere((c) => c.$1 == 'goTo');
    expect(jump.$2, ['2']);
  });

  journey('Go to place marks the word and leaves the reading place', (
    tester,
  ) async {
    await openAndShow(tester, 2);
    await close(tester);
    pendingPlace = (chapterId: 1, place: 'epubcfi(/4/1:40)');
    platform.page = null;
    unawaited(router.push('/novelReaderView', extra: 1));
    await pumpUntil(tester, () => platform.page != null);
    final page = platform.page!;
    page.send('ready');
    await settle(tester);
    expect((page.calls.single.$2.single as Map)['position'], {
      'cfi': 'epubcfi(/4/1:40)',
      'index': 0,
      'mark': true,
    });
    page
      ..send('opened', opened)
      ..show(0, 0.4, 'navigation');
    await settle(tester);
    page.show(0, 0.5, 'page');
    await settle(tester);
    await tester.tap(find.text('Back'));
    await settle(tester);
    expect(page.calls.last.$1, 'showPlace');
    expect(page.calls.last.$2.single, {'cfi': 'epubcfi(/4/2:0)', 'index': 1});
    await close(tester);
    expect((cfiOf(1), cfiOf(2), history()), (null, 'epubcfi(/4/2:0)', 2));
  });

  journey('Go to place after a finished chapter opens no other in History', (
    tester,
  ) async {
    await openAndShow(tester, 2);
    await close(tester);
    await whilePumping(
      tester,
      () => db.writeTxn(
        () async => db.chapters.put((await db.chapters.get(2))!..isRead = true),
      ),
    );
    pendingPlace = (chapterId: 1, place: 'epubcfi(/4/1:40)');
    platform.page = null;
    unawaited(router.push('/novelReaderView', extra: 1));
    await pumpUntil(tester, () => platform.page != null);
    platform.page!
      ..send('ready')
      ..send('opened', opened)
      ..show(0, 0.4, 'navigation');
    await settle(tester);
    await close(tester);
    expect((cfiOf(1), history()), (null, 2));
  });

  journey("the title opens the title's page, or goes back to it", (
    tester,
  ) async {
    final page = await openAndShow(tester, 1);
    page.send('chrome');
    await settle(tester);
    await tester.tap(find.text('Novel'));
    await settle(tester);
    expect(find.byType(BookReaderView), findsNothing);
    expect(find.text('The title'), findsOne);
    await close(tester);

    unawaited(router.push('/manga-reader/detail', extra: 1));
    await settle(tester);
    platform.page = null;
    unawaited(router.push('/novelReaderView', extra: 1));
    await pumpUntil(tester, () => platform.page != null);
    platform.page!.send('ready');
    await settle(tester);
    platform.page!
      ..send('opened', opened)
      ..show(0, 0, 'navigation');
    platform.page!.send('chrome');
    await settle(tester);
    await tester.tap(find.text('Novel'));
    await settle(tester);
    expect(find.byType(BookReaderView), findsNothing);
    expect(find.text('The title'), findsOne);
  });

  journey('the end of a web novel offers a chapter the source has since', (
    tester,
  ) async {
    var asked = 0;
    refreshed = () async {
      asked++;
      db.writeTxnSync(() {
        final row = Chapter(mangaId: 1, name: 'Chapter 4', url: '/4')..id = 4;
        db.chapters.putSync(row);
        row.manga.value = db.mangas.getSync(1);
        row.manga.saveSync();
      });
    };
    final page = await openAndShow(tester, 3);
    page.send('end');
    await settle(tester);
    expect(find.text('Next: Chapter 4'), findsOne);
    expect(asked, 1);
  });

  journey('its end says so where Downloaded only keeps back a chapter that '
      'came since', (tester) async {
    var asked = 0;
    refreshed = () async {
      if (++asked == 1) throw StateError('offline');
      db.writeTxnSync(() {
        final row = Chapter(mangaId: 1, name: 'Chapter 4', url: '/4')..id = 4;
        db.chapters.putSync(row);
        row.manga.value = db.mangas.getSync(1);
        row.manga.saveSync();
      });
    };
    final page = await openAndShow(tester, 3);
    db.writeTxnSync(
      () => db.settings.putSync(
        db.settings.getSync(227)!..downloadedOnlyMode = true,
      ),
    );
    page.send('end');
    await settle(tester);
    expect(asked, 2);
    expect(find.text('No more downloaded chapters'), findsOne);
    expect(find.text('Next: Chapter 4'), findsNothing);
  });

  const highlight = <String, Object?>{
    'id': 'h',
    'kind': 'highlight',
    'cfi': 'epubcfi(/6/4!/4/2,/1:0,/1:4)',
    'text': 'Once',
    'color': 'yellow',
    'created': 1,
    'updated': 1,
    'index': 1,
  };

  journey('a highlight and its note are kept with their chapter, deleted by '
      'a mark and brought back by Undo', (tester) async {
    final page = await openAndShow(tester, 1);
    List<BookAnnotation> kept(int id) =>
        decodeAnnotations(stored(id).annotations);

    page.send('annotation', {'op': 'add', 'annotation': highlight});
    await settle(tester);
    expect(kept(2).map((a) => (a.id, a.text, a.deleted)), [
      ('h', 'Once', false),
    ]);
    expect(kept(1), isEmpty);

    page.send('note', {'annotation': highlight});
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Why?');
    await tester.tap(find.text('Save'));
    await settle(tester);
    final noted = kept(2).single;
    expect((noted.note, noted.text), ('Why?', 'Once'));
    expect(noted.updated, greaterThan(1));

    final deleted = noted.updated + 1;
    page.send('annotation', {
      'op': 'delete',
      'annotation': {...noted.toJson(), 'deleted': true, 'updated': deleted},
    });
    await settle(tester);
    expect((kept(2).single.id, kept(2).single.deleted), ('h', true));
    expect(kept(1), isEmpty);

    // The clock must be past the deletion time first
    await tester.runAsync(() async {
      while (DateTime.now().millisecondsSinceEpoch <= deleted) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    });
    await tester.tap(find.text('Undo'));
    await settle(tester);
    final back = kept(2).single;
    expect((back.deleted, back.text, back.note), (false, 'Once', 'Why?'));
    expect(back.updated, greaterThan(deleted));
    expect(page.calls.last.$1, 'addAnnotation');
  });

  journey('a highlight made in incognito is not stored', (tester) async {
    final page = await openAndShow(tester, 1, incognito: true);
    page.send('annotation', {'op': 'add', 'annotation': highlight});
    await settle(tester);
    expect(
      [for (var i = 1; i <= 3; i++) stored(i).annotations],
      [null, null, null],
    );
    await tester.pump(const Duration(seconds: 4));
  });

  journey('closed, it gives back what it took of the phone', (tester) async {
    final page = await openAndShow(tester, 1);
    expect(KeepAwake.isHeld, isTrue);
    page.send('annotation', {
      'op': 'delete',
      'annotation': {
        'id': 'a',
        'kind': 'highlight',
        'cfi': 'epubcfi(/4/1:0)',
        'text': 'Once',
        'index': 0,
      },
    });
    await pumpUntil(
      tester,
      () => find.text('Undo').evaluate().isNotEmpty,
      what: 'the way back',
    );
    final asked = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        asked.add(call.method);
        return null;
      },
    );
    await close(tester);
    expect(KeepAwake.isHeld, isFalse);
    expect(find.text('Undo'), findsNothing);
    expect(asked, contains('SystemChrome.setEnabledSystemUIOverlays'));
  });
}
