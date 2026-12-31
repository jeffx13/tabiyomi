import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/services/chapter_removal.dart';
import 'package:mangayomi/services/download_manager/download_gate.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/listed_chapters.dart';
import 'package:mangayomi/services/update_manga_detail_providers.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../support/pump_until.dart';
import '../support/test_app.dart';
import '../support/test_db.dart';
import '../support/test_paths.dart';
import '../support/titles.dart';

void main() {
  late Isar db;

  setUp(() async {
    useTestFolders();
    db = await openTestDb();
    db.writeTxnSync(() {
      db.sources.putSync(
        Source(id: 1, name: 'Demo', lang: 'en', isAdded: true),
      );
      db.mangas.putSync(testManga(id: 1, sourceId: 1));
    });
  });

  Manga title() => db.mangas.getSync(1)!..chapters.loadSync();
  Iterable<String?> gone() => [
    for (final c in unlistedChapters(title())) c.name,
  ];

  group('a refresh', () {
    late ProviderContainer container;
    var listed = <MChapter>[];

    setUp(() {
      container = ProviderContainer(
        overrides: [
          getDetailProvider.overrideWith(
            (ref, args) async =>
                MManga(name: 'Series', link: '/Series', chapters: listed),
          ),
        ],
      );
      addTearDown(container.dispose);
    });
    tearDown(() => dbWriteQueue.run(() {}));

    Future<void> refresh(
      List<String> names, {
      Map<String, ChapterLock> locked = const {},
    }) async {
      listed = [
        for (final name in names)
          MChapter(name: name, url: '/$name', locked: locked[name]),
      ];
      container.invalidate(updateMangaDetailProvider);
      await container.read(
        updateMangaDetailProvider(
          mangaId: 1,
          isInit: false,
          showToast: false,
        ).future,
      );
    }

    bool unsure() =>
        isMissingUnsure(1, now: DateTime.now().millisecondsSinceEpoch);

    void aDayPasses() => db.writeTxnSync(() {
      for (final c in db.chapters.where().findAllSync()) {
        if (c.unlistedSince case final since?) {
          db.chapters.putSync(
            c..unlistedSince = since - const Duration(days: 1).inMilliseconds,
          );
        }
      }
    });

    test('tells of one that a look a day later lacks too, until it is listed '
        'again', () async {
      await refresh(['Chapter 3', 'Chapter 2', 'Chapter 1']);
      await refresh(['Chapter 2', 'Chapter 1']);
      await refresh(['Chapter 2', 'Chapter 1']);
      expect([gone(), unsure()], [isEmpty, false]);
      aDayPasses();
      expect([gone(), unsure()], [isEmpty, true]);
      await refresh(['Chapter 2', 'Chapter 1']);
      expect(
        [gone(), unsure()],
        [
          ['Chapter 3'],
          false,
        ],
      );
      await refresh(['Chapter 3', 'Chapter 2', 'Chapter 1']);
      expect([gone(), unsure()], [isEmpty, false]);
      expect(db.chapters.filter().unlistedSinceIsNotNull().countSync(), 0);
    });

    test('locks and unlocks what is here already', () async {
      List<ChapterLock?> locks() => [
        for (final c in title().chaptersInOrder()) c.locked,
      ];
      const names = ['Chapter 2', 'Chapter 1'];
      await refresh(names, locked: {'Chapter 2': ChapterLock.purchase});
      expect(locks(), [null, ChapterLock.purchase]);
      await refresh(names, locked: {'Chapter 1': ChapterLock.membership});
      expect(locks(), [ChapterLock.membership, null]);
    });

    test('says nothing of one that no list of the title ever had', () async {
      await refresh(['Chapter 2', 'Chapter 1']);
      db.writeTxnSync(
        () => db.chapters.putSync(
          Chapter(mangaId: 1, name: 'Chapter 9', url: '/9')
            ..manga.value = title(),
        ),
      );
      await refresh(['Chapter 2', 'Chapter 1']);
      aDayPasses();
      await refresh(['Chapter 2', 'Chapter 1']);
      expect([gone(), db.chapters.countSync()], [isEmpty, 3]);
    });
  });

  group('removing', () {
    late File file;

    setUp(() async {
      Chapter row(int id, String name, {String? group, bool read = false}) =>
          Chapter(
              id: id,
              mangaId: 1,
              name: name,
              url: '/$id',
              scanlator: group,
              isRead: read,
              lastPageRead: read ? '1' : '',
            )
            ..place = id
            ..manga.value = title();
      final last = row(4, 'Chapter 3', read: true)..isUnlisted = true;
      db.writeTxnSync(() {
        db.syncPreferences.putSync(
          SyncPreference(
            syncId: 1,
            server: SyncPreference.thisDeviceHost,
            syncOn: true,
          ),
        );
        db.chapters.putAllSync([
          row(1, 'Chapter 1', read: true),
          row(2, 'Chapter 2', group: 'Fox', read: true)..isUnlisted = true,
          row(3, 'Chapter 2', group: 'Owl'),
          last,
          row(5, 'Chapter 4'),
        ]);
        db.historys.putSync(
          History(
            id: 1,
            itemType: ItemType.manga,
            chapterId: 4,
            mangaId: 1,
            date: '100',
          )..chapter.value = last,
        );
        db.updates.putSync(
          Update(id: 1, mangaId: 1, chapterName: 'Chapter 3', date: '100')
            ..chapter.value = last,
        );
        db.downloads.putSync(
          Download(
            id: 4,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: true,
          )..chapter.value = last,
        );
      });
      final folder = (await downloadDirectories(last)).first;
      file = File(p.join(folder.path, '${downloadName(last)}.cbz'))
        ..createSync(recursive: true);
    });

    Object library() => (
      [
        for (final c in db.chapters.where().findAllSync())
          (c.id, c.isRead, c.manga.value?.id),
      ].toString(),
      db.historys.getSync(1)!.chapterId,
      db.historys.getSync(1)!.chapter.value?.name,
      db.updates
          .where()
          .findAllSync()
          .map((u) => u.chapter.value?.id)
          .toList()
          .toString(),
      db.downloads.countSync(),
      db.changedParts.countSync(),
    );

    Future<void> remove(WidgetTester tester, {void Function()? before}) async {
      await tester.pumpWidget(
        testApp(const Scaffold(), navigatorKey: navigatorKey),
      );
      var done = false;
      final manga = title();
      final asked = unlistedChapters(manga);
      before?.call();
      unawaited(
        removeChaptersWithUndo(manga, asked).whenComplete(() => done = true),
      );
      await pumpUntil(tester, () => done);
      await tester.pumpAndSettle();
    }

    void change(int id, void Function(Chapter) change) {
      final chapter = db.chapters.getSync(id)!;
      change(chapter);
      db.writeTxnSync(() => db.chapters.putSync(chapter));
    }

    testWidgets('leaves its copy read and History at the last one read, and '
        'Undo brings all of it back', (tester) async {
      final before = library();
      await remove(tester);
      final after = library();
      final message = find.text('2 chapters removed').evaluate().length;
      final kept = file.existsSync();
      await tester.tap(find.text('Undo'));
      await pumpUntil(tester, () => db.downloads.countSync() == 1);
      final undone = library();
      await tester.pump(const Duration(minutes: 1));
      await unmountAndClose(tester, db);
      expect(message, 1);
      expect(after, (
        [(1, true, 1), (3, true, 1), (5, false, 1)].toString(),
        3,
        'Chapter 2',
        '[]',
        0,
        3,
      ));
      expect(undone, before);
      expect((kept, file.existsSync()), (true, true));
    });

    testWidgets('leaves what its source lists again by then, and says so', (
      tester,
    ) async {
      final before = library();
      await remove(
        tester,
        before: () {
          for (final id in [2, 4]) {
            change(id, (c) => c.isUnlisted = null);
          }
        },
      );
      final after = library();
      final said = find.text('2 chapters back at Demo').evaluate().length;
      await tester.pump(const Duration(minutes: 1));
      await unmountAndClose(tester, db);
      expect((after, said, file.existsSync()), (before, 1, true));
    });

    testWidgets('and Undo keep the spot a strip was left at', (tester) async {
      change(
        4,
        (c) => c
          ..pageSpot = 0.5
          ..pageSpotAt = c.updatedAt,
      );
      await remove(tester);
      await tester.tap(find.text('Undo'));
      await pumpUntil(tester, () => db.downloads.countSync() == 1);
      final spot = db.chapters.getSync(4)!.spotToResume();
      await tester.pump(const Duration(minutes: 1));
      await unmountAndClose(tester, db);
      expect(spot, 0.5);
    });

    testWidgets('deletes the files once Undo is gone', (tester) async {
      await remove(tester);
      await tester.pump(const Duration(seconds: 12));
      await pumpUntil(tester, () => !file.existsSync());
      final left = chapterRepository.countByMangaId(1);
      await unmountAndClose(tester, db);
      expect(left, 3);
    });

    testWidgets('leaves what is open or being downloaded alone', (
      tester,
    ) async {
      final close = chapterRepository.retainForReading(db.chapters.getSync(4)!);
      addTearDown(close);
      final offered = gone().toList();
      scheduleDownload(2);
      addTearDown(() => unscheduleDownload(2));
      final downloading = gone().toList();
      await unmountAndClose(tester, db);
      expect(offered, ['Chapter 2']);
      expect(downloading, isEmpty);
    });
  });
}
