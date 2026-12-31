import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';

import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  setUp(openTestDb);

  test('without its source a title goes on at what was downloaded', () {
    final manga = testManga();
    final chapters = [
      for (var i = 1; i <= 4; i++) Chapter(mangaId: 0, name: 'Chapter $i'),
    ];
    void download(Chapter chapter, {bool done = true}) => isar.writeTxnSync(
      () => done
          ? isar.downloads.putSync(
              Download(
                id: chapter.id,
                succeeded: 1,
                failed: 0,
                total: 1,
                isDownload: true,
                isStartDownload: true,
              ),
            )
          : isar.downloads.deleteSync(chapter.id!),
    );
    isar.writeTxnSync(() {
      isar.settings.putSync(Settings());
      isar.mangas.putSync(manga);
      for (final chapter in chapters) {
        chapter.manga.value = manga;
        isar.chapters.putSync(chapter..mangaId = manga.id);
        chapter.manga.saveSync();
      }
    });
    String? opens() =>
        openableAt(isar.mangas.getSync(manga.id!)!, chapters[1])?.name;

    expect(opens(), isNull);
    download(chapters[0]);
    expect(opens(), 'Chapter 1');
    download(chapters[3]);
    expect(opens(), 'Chapter 4');
    download(chapters[1]);
    expect(opens(), 'Chapter 2');
    download(chapters[1], done: false);
    isar.writeTxnSync(
      () => isar.sources.putSync(
        Source(id: 1, name: 'Demo', lang: 'en', isAdded: true),
      ),
    );
    expect(opens(), 'Chapter 2');
  });
}
