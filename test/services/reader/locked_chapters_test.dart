import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/player/utils/picked_copy.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/services/download_manager/next_downloads.dart';
import 'package:mangayomi/services/reader/locked_chapters.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  late Isar db;
  late ProviderContainer container;

  Manga title() => db.mangas.getSync(1)!..chapters.loadSync();
  Chapter chapter(int id) => db.chapters.getSync(id)!..manga.loadSync();

  setUp(() async {
    db = await openTestDb();
    final manga = testManga(id: 1, itemType: ItemType.novel);
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      for (var i = 1; i <= 6; i++) {
        final row = Chapter(
          mangaId: 1,
          name: 'Chapter $i',
          url: '/$i',
          isRead: i < 3,
          locked: switch (i) {
            4 => ChapterLock.membership,
            5 => ChapterLock.purchase,
            _ => null,
          },
        )..id = i;
        row.manga.value = manga;
        db.chapters.putSync(row);
        row.manga.saveSync();
      }
    });
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  void change(int id, void Function(Chapter row) how) => db.writeTxnSync(() {
    final row = chapter(id);
    how(row);
    db.chapters.putSync(row);
  });

  void opened(int id) => db.writeTxnSync(() {
    final history = History(
      mangaId: 1,
      date: '1',
      itemType: ItemType.novel,
      chapterId: id,
    )..chapter.value = chapter(id);
    db.historys.putSync(history);
    history.chapter.saveSync();
  });

  void downloaded(int id) => db.writeTxnSync(
    () => db.downloads.putSync(
      Download(
        id: id,
        succeeded: 1,
        failed: 0,
        total: 1,
        isDownload: true,
        isStartDownload: false,
      ),
    ),
  );

  (int?, int?) around(int id) {
    final (:previous, :next) = ChapterControllerMixin.neighboursIn(
      title(),
      chapter(id),
    );
    return (previous?.id, next?.id);
  }

  test('what a source writes of a lock is read, and written the same', () {
    for (final (said, means) in [
      ('membership', ChapterLock.membership),
      ('purchase', ChapterLock.purchase),
      ('rental', ChapterLock.other),
      (true, ChapterLock.other),
      (false, null),
      (null, null),
      ('', null),
    ]) {
      final read = MChapter.fromJson({
        'name': 'A',
        'url': '/a',
        'locked': said,
      });
      expect(read.locked, means, reason: '$said');
      expect(MChapter.fromJson(read.toJson()).locked, means);
      expect(
        Chapter.fromJson(
          (Chapter(mangaId: 1, name: 'A', locked: means)..id = 1).toJson(),
        ).locked,
        means,
      );
    }
  });

  test('reading stops at a locked chapter, and does not pass over it', () {
    expect(around(2), (1, 3));
    expect(around(3), (2, null));
    expect(title().lockedAfter(chapter(3))?.id, 4);
    expect(title().lockedAfter(chapter(2)), isNull);
    expect(around(6), (null, null));
    expect(title().lockedAfter(chapter(6)), isNull);

    downloaded(4);
    expect(lockOf(chapter(4)), isNull);
    expect(around(3), (2, 4));
    change(5, (row) => row.locked = null);
    expect(around(4), (3, 5));
  });

  test('a title goes on only as far as its first locked chapter', () {
    final pickUps = container.read(pickUpsProvider);
    int? on(int last) => pickUps.after(title(), chapter(last)).id;
    expect(on(1), 3);
    opened(3);
    expect(lockedNextOf(title(), incognito: false), isNull);
    change(3, (row) => row.locked = ChapterLock.membership);
    expect(lockedNextOf(title(), incognito: false)?.id, 3);
    change(
      3,
      (row) => row
        ..locked = null
        ..isRead = true,
    );
    expect((on(3), on(1)), (3, 2));
    expect(lockedNextOf(title(), incognito: false)?.id, 4);
    change(4, (row) => row.locked = null);
    expect((on(3), on(1)), (4, 4));
    expect(lockedNextOf(title(), incognito: false), isNull);
  });

  test('without history the lock that counts is of the first one unread', () {
    expect(lockedNextOf(title(), incognito: false), isNull);
    change(3, (row) => row.isRead = true);
    expect(lockedNextOf(title(), incognito: false)?.id, 4);
  });

  test("a source's copy that is locked is not what plays", () {
    final other = testManga(id: 2, itemType: ItemType.novel);
    db.writeTxnSync(() {
      db.mangas.putSync(other);
      for (final i in [3, 4]) {
        final row = Chapter(
          mangaId: 2,
          name: 'Chapter $i',
          url: '/other/$i',
          locked: i == 3 ? ChapterLock.purchase : null,
        )..id = 20 + i;
        row.manga.value = other;
        db.chapters.putSync(row);
        row.manga.saveSync();
      }
    });
    final copies = db.mangas.getSync(2)!..chapters.loadSync();
    int? copyOf(int id) => copyIn(copies, chapter(id))?.id;
    expect((copyOf(3), copyOf(4), copyOf(6)), (3, 24, null));
  });

  test('downloads leave locked chapters out', () async {
    expect(
      [
        for (final c in selectNextDownloads(
          title().chaptersInOrder(),
          count: 2,
          downloads: const [],
        ))
          c.id,
      ],
      [3, 6],
    );
    final queued = await downloadRepository.enqueueAll([
      for (var i = 3; i <= 6; i++) chapter(i),
    ], byItself: true);
    expect([for (final c in queued) c.id], [3, 6]);
  });

  test('selecting all, a range or the rest leaves locked ones out', () {
    final all = title().chaptersInOrder();
    final selection = container.listen(chaptersListStateProvider, (_, _) {});
    final notifier = container.read(chaptersListStateProvider.notifier);
    List<int?> ids() => [for (final c in selection.read()) c.id];
    notifier.selectMany(all);
    expect(ids(), [1, 2, 3, 6]);
    notifier.clear();
    notifier
      ..update(all[2])
      ..selectRange(all[5], all);
    expect(ids(), [3, 6]);
    notifier.invert(all);
    expect(ids(), [1, 2]);
  });
}
