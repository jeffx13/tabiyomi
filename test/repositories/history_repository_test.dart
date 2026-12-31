import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/history_repository.dart';

import '../support/test_db.dart';
import '../support/titles.dart';

void main() {
  late Manga title;
  late Chapter chapter;

  setUp(() async {
    await openTestDb();
    title = testManga(id: 1);
    chapter = Chapter(id: 1, mangaId: 1, name: 'Chapter 1');
    isar.writeTxnSync(() {
      isar.mangas.putSync(title);
      isar.chapters.putSync(chapter..manga.value = title);
      chapter.manga.saveSync();
    });
  });

  test('two that read a title at once make one row of it', () async {
    await Future.wait([
      historyRepository.readNow(title, chapter, seconds: 40),
      historyRepository.readNow(title, chapter, seconds: 2),
    ]);
    final row = isar.historys.where().findAllSync().single;
    row.chapter.loadSync();
    expect((row.readingTimeSeconds, row.chapter.value?.id), (42, 1));
    expect(isar.mangas.getSync(1)!.lastRead, int.parse(row.date!));
  });

  test('a chapter opened that was read before is read again', () async {
    final next = Chapter(id: 2, mangaId: 1, name: 'Chapter 2');
    isar.writeTxnSync(() {
      isar.chapters.putSync(next..manga.value = title);
      next.manga.saveSync();
    });
    void finish(int id) => isar.writeTxnSync(
      () => isar.chapters.putSync(isar.chapters.getSync(id)!..isRead = true),
    );
    Future<bool?> openedAgain(Chapter opened) async {
      await historyRepository.readNow(title, opened);
      return historyRepository.findListed(1)!.again;
    }

    expect(await openedAgain(chapter), isFalse);
    finish(1);
    expect(await openedAgain(chapter), isFalse);
    expect(await openedAgain(next), isFalse);
    expect(await openedAgain(chapter), isTrue);
    expect(historyRepository.repeatedIds(), [1]);
  });

  test('a line read since it was removed stays', () async {
    await historyRepository.readNow(title, chapter);
    final row = isar.historys.where().findAllSync().single.id!;
    final asOf = historyRepository.datesOf([row]);
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await historyRepository.readNow(title, chapter);
    await historyRepository.takeOffUnchanged(asOf);
    expect(historyRepository.findListed(1), isNotNull);
    await historyRepository.takeOffUnchanged(historyRepository.datesOf([row]));
    expect(historyRepository.findListed(1), isNull);
  });

  test('a removed line leaves the time spent, and is back once its title is '
      'read again', () async {
    int lines() => {
      ...historyRepository.page([ItemType.manga], offset: 0, limit: 9),
      ...historyRepository.newestByItemType(ItemType.manga),
      ?historyRepository.getLatestHistory(),
    }.map((row) => row.id).toSet().length;
    Future<int?> time() async =>
        (await historyRepository.getReadingTimesByItemType(ItemType.manga))
            .single;

    await historyRepository.readNow(title, chapter, seconds: 40);
    expect(lines(), 1);
    await historyRepository.takeOff(
      await historyRepository.getIdsByItemType(ItemType.manga),
    );
    expect((lines(), await time()), (0, 40));

    await historyRepository.readNow(title, chapter, seconds: 2);
    expect((lines(), await time()), (1, 42));
  });

  test('a title taken off Continue is back once read again', () async {
    await historyRepository.readNow(title, chapter);
    await historyRepository.setOffContinue(1, true);
    expect(isar.historys.where().findAllSync().single.offContinue, isTrue);
    await historyRepository.readNow(title, chapter);
    expect(isar.historys.where().findAllSync().single.offContinue, isFalse);
  });

  test('the rows of a kind come newest first, and only theirs are heard '
      'of', () async {
    Future<void> read(int id, ItemType kind) async {
      final title = testManga(id: id, itemType: kind);
      final chapter = Chapter(id: id, mangaId: id, name: 'Chapter $id');
      isar.writeTxnSync(() {
        isar.mangas.putSync(title);
        isar.chapters.putSync(chapter..manga.value = title);
        chapter.manga.saveSync();
      });
      await historyRepository.readNow(title, chapter);
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }

    var heard = 0;
    final changes = historyRepository
        .watchKind(ItemType.manga)
        .listen((_) => heard++);
    await read(2, ItemType.manga);
    await read(3, ItemType.manga);
    await pumpEventQueue();
    final ofManga = heard;
    expect(ofManga, greaterThan(0));
    await read(4, ItemType.anime);
    await pumpEventQueue();
    expect(heard, ofManga);
    await changes.cancel();
    expect(
      historyRepository
          .newestByItemType(ItemType.manga)
          .map((row) => row.mangaId),
      [3, 2],
    );
  });

  test('time alone keeps the date', () async {
    await historyRepository.addTime(1, 20);
    expect(isar.historys.countSync(), 0);

    await historyRepository.readNow(title, chapter, seconds: 40);
    final read = isar.historys.where().findAllSync().single;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await historyRepository.addTime(1, 20);
    final row = isar.historys.where().findAllSync().single;
    expect(
      (row.readingTimeSeconds, row.date, row.updatedAt),
      (60, read.date, read.updatedAt),
    );
  });

  test('nothing of it comes after a restore that was asked for next', () async {
    final read = historyRepository.readNow(title, chapter, seconds: 40);
    await historyRepository.writeTransaction(() {
      isar.historys.clearSync();
      isar.mangas.clearSync();
    });
    await read;
    expect(isar.historys.countSync(), 0);

    await historyRepository.readNow(title, chapter, seconds: 40);
    expect((isar.historys.countSync(), isar.mangas.countSync()), (0, 0));
  });
}
