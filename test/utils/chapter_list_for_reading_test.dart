import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

import '../support/test_db.dart';

void main() {
  late Manga manga;

  Future<void> seed(
    void Function(Settings) configure, {
    bool unreadOnly = false,
    List<Chapter>? rows,
  }) async {
    manga = Manga(
      source: 'test',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: '',
      lang: 'en',
      link: '/test',
      name: 'Test',
      status: Status.ongoing,
      description: '',
      sourceId: 1,
    );
    final chapters =
        rows ??
        [
          for (final (name, scanlator, read) in [
            ('Chapter 1', 'A', true),
            ('Chapter 2', 'A', false),
            ('Chapter 2', 'B', false),
            ('Chapter 3', 'B', true),
            ('Chapter 4', 'B', false),
          ])
            Chapter(
              mangaId: 1,
              name: name,
              url: '/$name/$scanlator',
              scanlator: scanlator,
              isRead: read,
            ),
        ];
    await isar.writeTxn(() async {
      final settings = Settings();
      if (unreadOnly) {
        settings.chapterFilterUnreadList = [
          ChapterFilterUnread(mangaId: 1, type: 1),
        ];
      }
      configure(settings);
      await isar.settings.put(settings);
      manga.id = 1;
      await isar.mangas.put(manga);
      for (final c in chapters) {
        await isar.chapters.put(c);
        c.manga.value = manga;
        await c.manga.save();
      }
    });
    manga.chapters.loadSync();
  }

  List<String> names(List<Chapter> list) => [
    for (final c in list) '${c.name}/${c.scanlator}',
  ];

  Chapter chapter(String name, String scanlator) => manga.chapters.firstWhere(
    (c) => c.name == name && c.scanlator == scanlator,
  );

  setUp(openTestDb);

  test('by default one copy per number, the first one', () async {
    await seed((_) {});
    expect(names(manga.getChapterListForReading()), [
      'Chapter 1/A',
      'Chapter 2/A',
      'Chapter 3/B',
      'Chapter 4/B',
    ]);
  });

  test('the copy from the scanlator being read is kept', () async {
    await seed((_) {});
    expect(
      names(manga.getChapterListForReading(current: chapter('Chapter 3', 'B'))),
      ['Chapter 1/A', 'Chapter 2/B', 'Chapter 3/B', 'Chapter 4/B'],
    );
  });

  test('every copy when duplicates are not skipped', () async {
    await seed((s) => s.skipDuplicateChapters = false);
    expect(manga.getChapterListForReading(), hasLength(5));
  });

  test('read chapters are skipped, but not the one being read', () async {
    await seed((s) => s.skipReadChapters = true);
    expect(
      names(manga.getChapterListForReading(current: chapter('Chapter 3', 'B'))),
      ['Chapter 2/B', 'Chapter 3/B', 'Chapter 4/B'],
    );
  });

  test('the whole order has the read and the filtered ones too', () async {
    await seed((s) => s.skipReadChapters = true, unreadOnly: true);
    expect(names(manga.wholeReadingOrder(current: chapter('Chapter 3', 'B'))), [
      'Chapter 1/A',
      'Chapter 2/B',
      'Chapter 3/B',
      'Chapter 4/B',
    ]);
  });

  test('filtered chapters stay when they are not skipped', () async {
    await seed((_) {}, unreadOnly: true);
    expect(names(manga.getChapterListForReading()), [
      'Chapter 2/A',
      'Chapter 4/B',
    ]);

    final settings = isar.settings.getSync(227)!..skipFilteredChapters = false;
    await isar.writeTxn(() => isar.settings.put(settings));
    expect(manga.getChapterListForReading(), hasLength(4));
  });

  test('what is to be downloaded is not hidden for not being so', () async {
    await seed(
      (s) => s.chapterFilterDownloadedList = [
        ChapterFilterDownloaded(mangaId: 1, type: 1),
      ],
    );
    expect(manga.getChapterListForReading(), isEmpty);
    expect(manga.getChapterListForReading(toDownload: true), hasLength(4));
  });

  test(
    'with Downloaded only on, a title lists and goes on by its downloads',
    () async {
      await seed((s) => s.downloadedOnlyMode = true);
      Future<void> download(List<Chapter> chapters) => isar.writeTxn(() async {
        await isar.downloads.clear();
        await isar.downloads.putAll([
          for (final c in chapters)
            Download(
              id: c.id,
              succeeded: 1,
              failed: 0,
              total: 1,
              isDownload: true,
              isStartDownload: false,
            ),
        ]);
      });
      final second = chapter('Chapter 2', 'B');
      await download([second, chapter('Chapter 4', 'B')]);

      expect(
        names(manga.getSortedFilteredChapters()),
        unorderedEquals(['Chapter 2/B', 'Chapter 4/B']),
      );
      expect(names(manga.getChapterListForReading()), [
        'Chapter 2/B',
        'Chapter 4/B',
      ]);
      expect(
        names(
          manga.getChapterListForReading(current: chapter('Chapter 3', 'B')),
        ),
        ['Chapter 2/B', 'Chapter 3/B', 'Chapter 4/B'],
      );
      expect(manga.getChapterListForReading(toDownload: true), hasLength(4));

      await settingsRepository.update(
        (s) => s.chapterFilterDownloadedList = [
          ChapterFilterDownloaded(mangaId: 1, type: 2),
        ],
      );
      expect(manga.getSortedFilteredChapters(), hasLength(2));

      await settingsRepository.update((s) => s.skipFilteredChapters = false);
      expect(names(manga.getChapterListForReading()), [
        'Chapter 2/B',
        'Chapter 4/B',
      ]);

      expect(manga.holdsBackAfter(chapter('Chapter 4', 'B')), isFalse);
      await download([second]);
      expect(manga.holdsBackAfter(second), isTrue);

      await download(const []);
      expect(manga.getSortedFilteredChapters(), isEmpty);
      expect(firstUnreadChapterFor(manga)?.name, 'Chapter 2');

      manga.isLocalArchive = true;
      expect(manga.getSortedFilteredChapters(), hasLength(5));
      expect(manga.holdsBackAfter(second), isFalse);
    },
  );

  test('the chapter being read stays when a filter hides it', () async {
    await seed((_) {}, unreadOnly: true);
    expect(
      names(manga.getChapterListForReading(current: chapter('Chapter 3', 'B'))),
      ['Chapter 2/B', 'Chapter 3/B', 'Chapter 4/B'],
    );
  });

  test('a variety show\'s extras are next in line and unread', () async {
    Chapter row(String name, double number, {bool extra = false}) => Chapter(
      mangaId: 1,
      name: name,
      url: '/$name',
      number: number,
      isExtra: extra,
    );
    await seed(
      (_) {},
      rows: [row('第1期', 1), row('第1期纯享', 2, extra: true), row('第2期', 3)],
    );
    expect(names(manga.getChapterListForReading()), ['第1期/', '第1期纯享/', '第2期/']);
    expect(manga.unreadChaptersCount(isar.settings.getSync(227)!), 3);
  });

  test(
    'a chapter\'s copies have its exact number, and none without one',
    () async {
      Chapter row(String name, String scanlator) => Chapter(
        mangaId: 1,
        name: name,
        url: '/$name/$scanlator',
        scanlator: scanlator,
      );
      await seed(
        (_) {},
        rows: [
          row('Chapter 12', 'A'),
          row('Chapter 12', 'B'),
          row('Chapter 12.5', 'A'),
          row('Special', 'A'),
          row('Prologue', 'B'),
        ],
      );
      expect(names(manga.copiesOf([chapter('Chapter 12', 'A')])), [
        'Chapter 12/B',
      ]);
      expect(manga.copiesOf([chapter('Chapter 12.5', 'A')]), isEmpty);
      expect(manga.copiesOf([chapter('Special', 'A')]), isEmpty);
    },
  );

  test(
    'seasons stay apart when a filter hides their repeated numbers',
    () async {
      Chapter row(String name, bool read) =>
          Chapter(mangaId: 1, name: name, url: '/$name', isRead: read);
      await seed(
        (_) {},
        unreadOnly: true,
        rows: [
          for (final n in ['Episode 1', 'Episode 2', 'Episode 3']) row(n, true),
          for (final n in [
            'Season 2 Episode 1',
            'Season 2 Episode 2',
            'Season 2 Episode 3',
          ])
            row(n, true),
          row('Episode 5', false),
          row('Season 2 Episode 5', false),
          row('Episode 6', false),
          row('Episode 7', false),
        ],
      );
      expect(names(manga.getChapterListForReading()), [
        'Episode 5/',
        'Episode 6/',
        'Episode 7/',
        'Season 2 Episode 5/',
      ]);
    },
  );
}
