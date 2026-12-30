import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

import '../support/test_db.dart';
import '../support/titles.dart';

void main() {
  setUp(openTestDb);

  test('save queues behind an active async Isar write', () async {
    final transactionStarted = Completer<void>();
    final releaseTransaction = Completer<void>();
    final activeTransaction = isar.writeTxn(() async {
      transactionStarted.complete();
      await releaseTransaction.future;
    });
    await transactionStarted.future;

    final manga = testManga();

    final save = mangaRepository.save(manga);
    await pumpEventQueue();
    expect(isar.mangas.countSync(), 0);

    releaseTransaction.complete();
    await activeTransaction;
    await save;

    expect(manga.id, isNotNull);
    expect(isar.mangas.getSync(manga.id!)?.favorite, true);
  });

  test(
    'a source found for a title is no change for the other devices',
    () async {
      final manga = testManga();
      await mangaRepository.save(manga);
      final before = isar.mangas.getSync(manga.id!)!.updatedAt!;

      await Future<void>.delayed(const Duration(milliseconds: 2));
      await mangaRepository.bindSource(manga.id!, 5);

      expect(isar.mangas.getSync(manga.id!)!.sourceId, 5);
      expect(mangaRepository.getChangedSince(before + 1), isEmpty);
    },
  );

  test('a title is found by a part of its name, or its pinyin', () async {
    for (final name in ['凡人修仙传', 'Frieren', '第一序列']) {
      await mangaRepository.save(testManga(name: name));
    }
    Future<List<String?>> found(String typed) async => [
      for (final id
          in await mangaRepository
              .watchLibraryIdsByItemTypeAndSearch(ItemType.manga, typed)
              .first)
        mangaRepository.getById(id).name,
    ];
    expect(await found('fanren'), ['凡人修仙传']);
    expect(await found('修仙'), ['凡人修仙传']);
    expect(await found('FRI'), ['Frieren']);
    expect(await found(''), hasLength(3));
  });
}
