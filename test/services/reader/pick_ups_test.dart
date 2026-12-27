import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';

import '../../support/pump_until.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  setUp(openTestDb);

  test('where a title goes on follows what is read, and the bookmarks its list '
      'shows by', () async {
    final manga = testManga();
    final chapters = [
      for (var i = 1; i <= 4; i++) Chapter(mangaId: 0, name: 'Chapter $i'),
    ];
    isar.writeTxnSync(() {
      isar.settings.putSync(Settings());
      isar.mangas.putSync(manga);
      for (final chapter in chapters) {
        chapter.manga.value = manga;
        isar.chapters.putSync(
          chapter
            ..mangaId = manga.id
            ..isRead = chapter == chapters.first,
        );
        chapter.manga.saveSync();
      }
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final pickUps = container.read(pickUpsProvider);
    String? next() =>
        pickUps.after(isar.mangas.getSync(manga.id!)!, chapters.first).name;
    void mark(Chapter chapter, {bool read = false, bool bookmarked = false}) =>
        isar.writeTxnSync(
          () => isar.chapters.putSync(
            chapter
              ..isRead = read
              ..isBookmarked = bookmarked,
          ),
        );

    expect(next(), 'Chapter 2');
    mark(chapters[1], read: true);
    expect(next(), 'Chapter 3');

    isar.writeTxnSync(
      () => isar.settings.putSync(
        isar.settings.getSync(227)!
          ..chapterFilterBookmarkedList = [
            ChapterFilterBookmarked()
              ..mangaId = manga.id
              ..type = 1,
          ],
      ),
    );
    mark(chapters[3], bookmarked: true);
    expect(next(), 'Chapter 4');
    mark(chapters[2], bookmarked: true);
    expect(next(), 'Chapter 3');

    void download(Chapter chapter) => isar.writeTxnSync(
      () => isar.downloads.putSync(
        Download(
          id: chapter.id,
          succeeded: 1,
          failed: 0,
          total: 1,
          isDownload: true,
          isStartDownload: false,
        ),
      ),
    );
    isar.writeTxnSync(
      () => isar.settings.putSync(Settings()..downloadedOnlyMode = true),
    );
    expect(next(), 'Chapter 1');
    download(chapters[3]);
    expect(next(), 'Chapter 1');
    await waitUntil(() => next() == 'Chapter 4');
    expect(
      pickUpAfter(manga, chapters.first, toDownload: true).name,
      'Chapter 3',
    );
    download(chapters[2]);
    await waitUntil(() => next() == 'Chapter 3');
  });
}
