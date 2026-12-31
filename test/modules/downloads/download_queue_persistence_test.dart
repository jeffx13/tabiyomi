import 'dart:async';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/downloads/providers/download_provider.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/downloads/providers/queue_next_downloads.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:mangayomi/services/download_manager/download_round.dart';

import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';
import '../../support/titles.dart';

void main() {
  late Isar database;

  setUp(() async {
    database = await openTestDb();
  });

  test('enqueue waits for persistence and preserves queue entries', () async {
    final first = Chapter(id: 316, mangaId: 1, name: 'Episode 316');
    final second = Chapter(id: 1211, mangaId: 2, name: 'Episode 1211');
    database.writeTxnSync(() => database.chapters.putAllSync([first, second]));
    await downloadRepository.enqueue(first);
    final active = downloadRepository.getById(316)!..succeeded = 42;
    await downloadRepository.save(active);

    final release = Completer<void>();
    final blocked = dbWriteQueue.run(() => release.future);
    var saved = false;
    final pending = downloadRepository
        .enqueue(second)
        .then((_) => saved = true);
    await Future<void>.delayed(Duration.zero);
    expect(saved, isFalse);
    release.complete();
    await blocked;
    await pending;

    await Future.wait([
      downloadRepository.enqueue(first),
      downloadRepository.enqueue(second),
    ]);
    expect(downloadRepository.getAll(), hasLength(2));
    expect(downloadRepository.getById(316)?.succeeded, 42);
  });

  test('starting the queue never deletes existing entries', () async {
    final chapters = [
      Chapter(id: 316, mangaId: 1, name: 'Episode 316'),
      Chapter(id: 1, mangaId: 2, name: 'Episode 1'),
    ];
    database.writeTxnSync(() => database.chapters.putAllSync(chapters));
    for (final chapter in chapters) {
      await downloadRepository.enqueue(chapter);
    }
    final started = <int>[];
    final container = ProviderContainer(
      overrides: [
        downloadChapterProvider.overrideWith((ref, argument) async {
          started.add(argument.chapter.id!);
          DownloadGate.instance.giveUp(argument.chapter.id!);
        }),
      ],
    );
    addTearDown(container.dispose);

    await container.read(processDownloadsProvider.future);
    await dbWriteQueue.run(() {});
    expect(started.toSet(), {1, 316});
    expect(downloadRepository.getAll(), hasLength(2));
    expect(await downloadRepository.getPendingStarted(), hasLength(2));
  });

  test('one that waits its turn goes first once it is asked for', () async {
    final chapters = [
      for (var i = 1; i <= 3; i++) Chapter(id: i, mangaId: 1, name: 'Part $i'),
    ];
    database.writeTxnSync(() {
      database.settings.putSync(Settings());
      database.chapters.putAllSync(chapters);
    });
    await downloadRepository.enqueueAll(chapters, byItself: true);
    scheduleDownloads([1, 2, 3]);
    addTearDown(() => [1, 2, 3].forEach(unscheduleDownload));
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await startDownload(container, chapters[2]);
    final queue = DownloadQueueOrder.sorted(downloadRepository.getAll());
    expect([for (final record in queue) record.id], [3, 1, 2]);
    expect([for (final record in queue) record.byItself], [false, true, true]);
  });

  test('one that runs begins again as it is asked for now, whatever holds the '
      'queue', () async {
    final chapter = Chapter(id: 1, mangaId: 1, name: 'Part 1');
    database.writeTxnSync(() {
      database.settings.putSync(Settings());
      database.chapters.putSync(chapter);
    });
    final runs = <({bool? useWifi, Completer<void> ends})>[];
    final container = ProviderContainer(
      overrides: [
        downloadChapterProvider.overrideWith((ref, argument) async {
          final id = argument.chapter.id!;
          scheduleDownload(id);
          final run = (useWifi: argument.useWifi, ends: Completer<void>());
          runs.add(run);
          await DownloadGate.instance.acquire(
            id: id,
            sourceKey: 'source',
            maxConcurrent: 1,
            delaySeconds: 0,
          );
          await run.ends.future;
          DownloadGate.instance.release('source');
          unscheduleDownload(id);
        }),
      ],
    );
    addTearDown(container.dispose);
    downloadsPaused.value = true;
    addTearDown(() => downloadsPaused.value = false);

    await startDownload(container, chapter);
    await pumpEventQueue();
    final again = startDownload(container, chapter, useWifi: false);
    await pumpEventQueue();
    expect(runs, hasLength(1), reason: 'the first one is still ending');

    runs.single.ends.complete();
    await again;
    expect([for (final run in runs) run.useWifi], [null, false]);
    expect(isDownloadPausedFor(1), isFalse);
    runs.last.ends.complete();
    await pumpEventQueue();
  });

  test('a long queue makes only the downloads that get a turn', () async {
    final chapters = [
      for (var i = 1; i <= 100; i++)
        Chapter(id: i, mangaId: i, name: 'Episode $i'),
    ];
    database.writeTxnSync(() => database.chapters.putAllSync(chapters));
    await downloadRepository.enqueueAll(chapters);
    final made = <int>[];
    final turns = <int, Completer<void>>{};
    final container = ProviderContainer(
      overrides: [
        downloadChapterProvider.overrideWith((ref, argument) async {
          final id = argument.chapter.id!;
          made.add(id);
          final turn = turns[id] = Completer<void>();
          await DownloadGate.instance.acquire(
            id: id,
            sourceKey: 'source $id',
            maxConcurrent: 2,
            delaySeconds: 0,
          );
          await turn.future;
          DownloadGate.instance.release('source $id');
          unscheduleDownload(id);
        }),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(DownloadGate.instance.dropOffered);
    database.writeTxnSync(
      () => database.settings.putSync(Settings()..concurrentDownloads = 2),
    );

    await container.read(processDownloadsProvider.future);
    await pumpEventQueue();
    expect(made, [1, 2]);
    expect(scheduledDownloads.value, hasLength(100));

    turns[1]!.complete();
    await pumpEventQueue();
    expect(made, [1, 2, 3]);

    DownloadGate.instance.dropOffered();
    turns[2]!.complete();
    turns[3]!.complete();
    await pumpEventQueue();
    expect(made, hasLength(3));
    expect(scheduledDownloads.value, isEmpty);
  });

  test(
    'enqueue retries failures without resetting completed entries',
    () async {
      final chapter = Chapter(id: 1, mangaId: 1, name: 'Episode 1');
      database.writeTxnSync(() => database.chapters.putSync(chapter));
      await downloadRepository.enqueue(chapter);
      await downloadRepository.save(
        downloadRepository.getById(1)!
          ..failed = 1
          ..isStartDownload = false,
      );
      await downloadRepository.enqueue(chapter);
      expect(downloadRepository.getById(1)?.failed, 0);
      expect(downloadRepository.getById(1)?.isStartDownload, true);

      await downloadRepository.save(
        downloadRepository.getById(1)!
          ..succeeded = 100
          ..isDownload = true,
      );
      await downloadRepository.enqueue(chapter);
      expect(downloadRepository.getById(1)?.isDownload, true);
      expect(downloadRepository.getById(1)?.succeeded, 100);
    },
  );

  test(
    'the next of several titles queue, and unloaded titles are named',
    () async {
      final read = testManga(id: 1, name: 'Begun partway', sourceId: 1)
        ..lastUpdate = 1;
      final empty = testManga(id: 2, name: 'Never loaded', sourceId: 1)
        ..lastUpdate = 1;
      final chapters = [
        for (var i = 1; i <= 5; i++)
          Chapter(id: i, mangaId: 1, name: 'Chapter $i')..manga.value = read,
      ];
      database.writeTxnSync(() {
        database.mangas.putAllSync([read, empty]);
        database.chapters.putAllSync(chapters);
        database.historys.putSync(
          History(mangaId: 1, chapterId: 3, itemType: ItemType.manga, date: '1')
            ..chapter.value = chapters[2],
        );
      });
      final container = ProviderContainer(
        overrides: [
          downloadChapterProvider.overrideWith((ref, argument) async {}),
        ],
      );
      addTearDown(container.dispose);

      final result = await queueNextDownloads(container, [
        database.mangas.getSync(1)!,
        database.mangas.getSync(2)!,
      ], count: 2);

      expect(result.queued.map((c) => c.id), [3, 4]);
      expect(result.unloaded.map((m) => m.name), ['Never loaded']);
      expect(downloadRepository.getAll().map((d) => d.id), [3, 4]);

      database.writeTxnSync(
        () => database.chapters.putSync(chapters[0]..isRead = true),
      );
      final title = [database.mangas.getSync(1)!];
      final unread = await queueNextDownloads(
        container,
        title,
        count: null,
        unreadOnly: true,
      );
      expect(unread.queued.map((c) => c.id), unorderedEquals([2, 5]));
      final all = await queueNextDownloads(container, title, count: null);
      expect(all.queued.map((c) => c.id), [1]);

      database.writeTxnSync(() {
        database.downloads.clearSync();
        database.chapters.putSync(chapters[2]..isRead = true);
        database.settings.putSync(Settings()..downloadedOnlyMode = true);
      });
      final next = await queueNextDownloads(container, title, count: 2);
      expect(next.queued.map((c) => c.id), [4, 5]);
      await dbWriteQueue.run(() {});
    },
  );

  testWidgets('where all is read the next and the unread say so', (
    tester,
  ) async {
    await tester.pumpWidget(testApp(const SizedBox()));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final (id, kind, said) in [
      (1, ItemType.manga, 'Nothing unread to download'),
      (2, ItemType.anime, 'Nothing unwatched to download'),
    ]) {
      final title = testManga(id: id, name: 'Read', sourceId: 1)
        ..itemType = kind;
      database.writeTxnSync(() {
        database.mangas.putSync(title);
        database.chapters.putSync(
          Chapter(id: id, mangaId: id, name: 'One', isRead: true)
            ..manga.value = title,
        );
      });
      for (final (count, unreadOnly) in [(null, true), (5, false)]) {
        final result = await queueNextDownloads(
          container,
          [title],
          count: count,
          unreadOnly: unreadOnly,
        );
        await tester.pumpAndSettle();
        expect(result.queued, isEmpty);
        expect(find.text(said), findsOneWidget);
        BotToast.cleanAll();
        await tester.pumpAndSettle();
      }
      database.writeTxnSync(
        () => database.chapters.putSync(
          Chapter(
            id: id + 10,
            mangaId: id,
            name: 'Two',
            locked: ChapterLock.purchase,
          )..manga.value = title,
        ),
      );
      await queueNextDownloads(container, [title], count: 5);
      await tester.pumpAndSettle();
      expect(
        find.text('Nothing to download: the rest is locked'),
        findsOneWidget,
      );
      BotToast.cleanAll();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Undo ends what was queued, and leaves what had failed as it '
      'was', (tester) async {
    await tester.pumpWidget(testApp(const SizedBox()));
    useTestFolders();
    final chapters = [
      for (var i = 1; i <= 3; i++) Chapter(id: i, mangaId: 1, name: 'Part $i'),
    ];
    final title = testManga(id: 1, name: 'Title');
    final container = ProviderContainer(
      overrides: [
        downloadChapterProvider.overrideWith((ref, argument) async {
          final id = argument.chapter.id!;
          DownloadGate.instance.giveUp(id);
          scheduleDownload(id);
          if (id == 3) {
            await downloadRepository.change(id, (r) => r.isDownload = true);
          } else {
            while (!isDownloadPausedFor(id) &&
                !isDownloadCancelled(argument.chapter)) {
              await Future<void>.delayed(const Duration(milliseconds: 10));
            }
          }
          unscheduleDownload(id);
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      database.writeTxnSync(() {
        database.settings.putSync(Settings());
        database.mangas.putSync(title);
        database.chapters.putAllSync(chapters);
        for (final chapter in chapters) {
          chapter.manga
            ..value = title
            ..saveSync();
        }
      });
      await downloadRepository.enqueue(chapters.first);
      await downloadRepository.change(
        1,
        (record) => record
          ..isStartDownload = false
          ..failed = 1
          ..error = 'No answer',
      );
      await queueDownloads(container, chapters, undo: true);
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();
    expect(downloadRepository.getAll(), hasLength(3));
    expect(isDownloadScheduled(1), isTrue);

    await tester.runAsync(() async {
      await tester.tap(find.text('Undo'));
      for (var i = 0; i < 100 && downloadRepository.getAll().length > 1; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await pumpEventQueue();
    });
    final left = downloadRepository.getAll().single;
    expect((left.id, left.failed, left.error), (1, 1, 'No answer'));
    expect(scheduledDownloads.value, isEmpty);
    BotToast.cleanAll();
    await tester.pumpAndSettle();
  });

  test('the queue canceled as a whole takes along what would be tried '
      'again', () async {
    final chapters = [
      for (var i = 1; i <= 3; i++)
        Chapter(id: i, mangaId: 1, name: 'Part $i')
          ..manga.value = testManga(id: 1, name: 'Title'),
    ];
    database.writeTxnSync(() {
      database.settings.putSync(Settings());
      database.chapters.putAllSync(chapters);
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final chapter in chapters) {
      await downloadRepository.enqueue(chapter);
    }
    scheduleDownloads([1]);
    addTearDown(() => unscheduleDownload(1));
    final soon = DateTime.now().millisecondsSinceEpoch + 50000;
    for (final (id, retryAt) in [(2, soon), (3, null)]) {
      await downloadRepository.change(
        id,
        (record) => record
          ..isStartDownload = false
          ..failed = 1
          ..retryAt = retryAt,
      );
    }
    scheduleTries(container);
    expect(downloadRetryDue.value, isTrue);

    await cancelQueue(container);
    expect([for (final d in downloadRepository.getAll()) d.id], [3]);
    expect(downloadRetryDue.value, isFalse);
  });

  testWidgets('Undo after a failed one finished puts back its whole record', (
    tester,
  ) async {
    await tester.pumpWidget(testApp(const SizedBox()));
    useTestFolders();
    final title = testManga(id: 1, name: 'Title');
    final chapter = Chapter(id: 1, mangaId: 1, name: 'Part 1');
    final container = ProviderContainer(
      overrides: [
        downloadChapterProvider.overrideWith((ref, argument) async {}),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      database.writeTxnSync(() {
        database.settings.putSync(Settings());
        database.mangas.putSync(title);
        database.chapters.putSync(chapter..manga.value = title);
      });
      await downloadRepository.enqueue(chapter);
      await downloadRepository.change(
        1,
        (record) => record
          ..isStartDownload = false
          ..failed = 1,
      );
      await queueDownloads(container, [chapter], undo: true);
      await downloadRepository.change(1, (record) => record.isDownload = true);
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(find.text('Undo'));
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final record = downloadRepository.getById(1);
        if (record?.failed == 1) break;
      }
      await pumpEventQueue();
    });
    final record = downloadRepository.getById(1)!..chapter.loadSync();
    expect((record.failed, record.chapter.value?.id), (1, 1));
    BotToast.cleanAll();
    await tester.pumpAndSettle();
  });

  test('mobile data is for that queue, its later tries among it', () async {
    final chapter = Chapter(id: 1, mangaId: 1, name: 'Part 1');
    database.writeTxnSync(() {
      database.settings.putSync(Settings());
      database.chapters.putSync(chapter);
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    addTearDown(() => mobileDataAllowed.value = false);
    mobileDataAllowed.value = true;
    await downloadRepository.enqueue(chapter);
    await downloadRepository.change(
      1,
      (record) => record
        ..isStartDownload = false
        ..failed = 1
        ..retryAt = DateTime.now().millisecondsSinceEpoch + 60000,
    );
    await settleDownloadRound(container);
    expect(mobileDataAllowed.value, isTrue);

    await downloadRepository.deleteAll([1]);
    await settleDownloadRound(container);
    expect(mobileDataAllowed.value, isFalse);
  });

  testWidgets('what is queued is said in the words of its kind', (
    tester,
  ) async {
    await tester.pumpWidget(testApp(const SizedBox()));
    final container = ProviderContainer(
      overrides: [
        downloadChapterProvider.overrideWith((ref, argument) async {}),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(() => downloadsPaused.value = false);
    for (final (id, kind, paused, said) in [
      (1, ItemType.manga, false, '1 chapter queued'),
      (2, ItemType.anime, false, '1 episode queued'),
      (3, ItemType.anime, true, '1 episode queued. Downloads are paused.'),
    ]) {
      final title = testManga(id: id, name: 'Title $id', itemType: kind);
      database.writeTxnSync(() {
        database.mangas.putSync(title);
        database.chapters.putSync(
          Chapter(id: id, mangaId: id, name: 'One')..manga.value = title,
        );
      });
      downloadsPaused.value = paused;
      await tester.runAsync(() async {
        await queueDownloads(container, [database.chapters.getSync(id)!]);
        await dbWriteQueue.run(() {});
      });
      await tester.pumpAndSettle();
      expect(find.text(said), findsOneWidget);
      BotToast.cleanAll();
      await tester.pumpAndSettle();
    }
  });
}
