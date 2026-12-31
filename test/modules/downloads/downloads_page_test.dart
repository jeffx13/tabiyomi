import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/downloads_page.dart';
import 'package:mangayomi/modules/downloads/providers/download_provider.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart'
    hide hasFailed;
import 'package:mangayomi/modules/downloads/widgets/queue_rows.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';
import '../../support/titles.dart';

class _Anime extends CurrentKind {
  @override
  ItemType build() => ItemType.anime;
}

void main() {
  late Isar db;

  setUp(() async {
    useTestFolders();
    db = await openTestDb();
  });

  void queue(int id, ItemType kind, {required int count, int failed = 0}) {
    final title = testManga(id: id, name: 'Title $id', sourceId: 1)
      ..itemType = kind;
    db.writeTxnSync(() {
      db.mangas.putSync(title);
      for (var i = 1; i <= count; i++) {
        final chapter = Chapter(
          id: id * 100 + i,
          mangaId: id,
          name: 'Chapter $id.$i',
        )..manga.value = title;
        db.chapters.putSync(chapter);
        db.downloads.putSync(
          Download(
              id: chapter.id,
              succeeded: 0,
              failed: i <= failed ? 1 : 0,
              total: 100,
              isDownload: false,
              isStartDownload: i > failed,
            )
            ..error = i <= failed ? 'No answer' : null
            ..chapter.value = chapter,
        );
      }
    });
  }

  Future<List<int>> open(WidgetTester tester) async {
    final started = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadChapterProvider.overrideWith((ref, args) async {
            started.add(args.chapter.id!);
          }),
          processDownloadsProvider.overrideWith((ref) async {}),
        ],
        child: testApp(const DownloadsPage()),
      ),
    );
    await pumpUntil(
      tester,
      () => find.byType(QueuedTitleRow).evaluate().isNotEmpty,
    );
    return started;
  }

  bool hasFailed(int id) => db.downloads.getSync(id)!.failed == 1;

  testWidgets('a title is there once, and unfolds what it has queued', (
    tester,
  ) async {
    queue(1, ItemType.manga, count: 8, failed: 1);
    final started = await open(tester);
    expect(find.byType(DownloadsCover), findsOneWidget);
    expect(find.textContaining('7 waiting · 1 failed'), findsOneWidget);
    expect(find.byType(QueuedChapterRow), findsNothing);

    await tester.tap(find.byType(QueuedTitleRow));
    await tester.pumpAndSettle();
    expect(find.byType(QueuedChapterRow), findsNWidgets(5));
    expect(
      find.descendant(
        of: find.byType(QueuedChapterRow).first,
        matching: find.text('No answer'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Retry'));
    await pumpUntil(tester, () => started.isNotEmpty, what: 'the retry');
    expect(started, [101]);

    final more = find.text('Show 3 more');
    await tester.scrollUntilVisible(more, 100);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('1.8', findRichText: true),
      200,
    );

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel all downloads'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel all downloads').last);
    await pumpUntil(tester, () => db.downloads.countSync() == 0);
    await tester.pump(const Duration(seconds: 2));
    await unmountAndClose(tester, db);
  });

  testWidgets('what failed is asked for again by kind, or all of it', (
    tester,
  ) async {
    queue(1, ItemType.novel, count: 3, failed: 2);
    queue(2, ItemType.manga, count: 2, failed: 1);
    await open(tester);
    expect(find.text('3 failed'), findsOneWidget);
    expect(find.text('No answer (3)'), findsOneWidget);

    Finder button(String label) =>
        find.widgetWithText(ShioriButton, label, skipOffstage: false);
    await tester.tap(button('Manga · 1'));
    await pumpUntil(tester, () => !hasFailed(201));
    expect((hasFailed(101), hasFailed(102)), (true, true));
    await pumpUntil(tester, () => button('Manga · 1').evaluate().isEmpty);

    await tester.tap(button('Retry all'));
    await pumpUntil(tester, () => !hasFailed(101) && !hasFailed(102));
    await pumpUntil(tester, () => button('Retry all').evaluate().isEmpty);
    await unmountAndClose(tester, db);
  });

  testWidgets('the number at Queue is what is still to come', (tester) async {
    queue(1, ItemType.manga, count: 5, failed: 2);
    await open(tester);
    expect(find.text('Queue · 3'), findsOneWidget);
    await unmountAndClose(tester, db);
  });

  testWidgets('Library on an empty page goes to the kind one was in', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const DownloadsPage()),
        GoRoute(path: '/AnimeLibrary', builder: (_, _) => const Text('anime')),
        GoRoute(path: '/MangaLibrary', builder: (_, _) => const Text('manga')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentKindProvider.overrideWith(_Anime.new)],
        child: testRouterApp(router),
      ),
    );
    final library = find.text('Library');
    await pumpUntil(tester, () => library.evaluate().isNotEmpty);
    await tester.tap(library);
    await tester.pumpAndSettle();
    expect(find.text('anime'), findsOneWidget);
    await unmountAndClose(tester, db);
  });

  testWidgets('a chip narrows the queue to a kind', (tester) async {
    queue(1, ItemType.novel, count: 2);
    queue(2, ItemType.anime, count: 1);
    await open(tester);
    expect(find.byType(QueuedTitleRow), findsNWidgets(2));
    await tester.tap(find.widgetWithText(FilterChip, 'Anime · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Title 2'), findsOneWidget);
    expect(find.text('Title 1'), findsNothing);
    await unmountAndClose(tester, db);
  });

  testWidgets('a title pauses alone, and goes on from there', (tester) async {
    queue(1, ItemType.novel, count: 2);
    queue(2, ItemType.manga, count: 1);
    await open(tester);
    await tester.tap(find.byType(QueuedTitleRow).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ShioriButton, 'Pause'));
    await pumpUntil(tester, () => find.text('2 paused').evaluate().isNotEmpty);
    expect(db.downloads.getSync(101)!.paused, isTrue);
    expect(db.downloads.getSync(201)!.paused, isNot(true));

    await tester.tap(find.widgetWithText(ShioriButton, 'Resume'));
    await pumpUntil(tester, () => find.text('2 paused').evaluate().isEmpty);
    expect(db.downloads.getSync(101)!.paused, isNot(true));
    await unmountAndClose(tester, db);
  });

  testWidgets('a held title is moved, or let go shows what it can do', (
    tester,
  ) async {
    queue(1, ItemType.novel, count: 2);
    queue(2, ItemType.novel, count: 1);
    await open(tester);
    final first = tester.getCenter(find.text('Title 1'));
    final hand = await tester.startGesture(first);
    await tester.pump(kLongPressTimeout + kPressTimeout);
    for (var i = 0; i < 12; i++) {
      await hand.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await hand.up();
    await tester.pumpAndSettle();
    expect(DownloadQueueOrder.order, [201, 101, 102]);
    expect(
      tester.getCenter(find.text('Title 2')).dy,
      lessThan(tester.getCenter(find.text('Title 1')).dy),
    );

    await tester.longPress(find.text('Title 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move title to top'));
    await tester.pumpAndSettle();
    expect(DownloadQueueOrder.order, [101, 102, 201]);
    await unmountAndClose(tester, db);
  });

  testWidgets('a download holding a slot with no share yet is downloading', (
    tester,
  ) async {
    queue(1, ItemType.manga, count: 1);
    await open(tester);
    final waiting = find.text('WAITING · 1 LEFT');
    expect(waiting, findsOneWidget);

    // Granted on the test clock, so pump instead of awaiting
    unawaited(
      DownloadGate.instance.acquire(
        id: 101,
        sourceKey: 'demo',
        maxConcurrent: 1,
        delaySeconds: 0,
      ),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(waiting, findsNothing);

    DownloadGate.instance.release('demo');
    await tester.pump();
    expect(waiting, findsOneWidget);
    await unmountAndClose(tester, db);
  });
}
