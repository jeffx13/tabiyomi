import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/migration/models/mass_migration_models.dart';
import 'package:mangayomi/modules/migration/services/mass_migration_service.dart';
import 'package:mangayomi/modules/more/statistics/statistics_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

import '../../support/test_db.dart';

void main() {
  late Isar db;

  setUp(() async => db = await openTestDb());

  final to = Source(id: 2, name: 'New', lang: 'en')..itemType = ItemType.anime;

  Manga stored(
    String name,
    Map<String, bool> episodes, {
    String? trailer,
    String source = 'Old',
    String lang = 'en',
  }) => db.writeTxnSync(() {
    final id = db.mangas.putSync(
      Manga(
        name: name,
        source: source,
        sourceId: lang == 'en' ? 1 : 3,
        lang: lang,
        link: '/old/$name',
        itemType: ItemType.anime,
        author: 'Its author',
        artist: 'Its artist',
        genre: const ['Drama'],
        imageUrl: null,
        description: 'What it is about',
        status: Status.ongoing,
        favorite: true,
      ),
    );
    for (final (at, MapEntry(key: episode, value: watched))
        in episodes.entries.indexed) {
      db.chapters.putSync(
        Chapter(
            mangaId: id,
            name: episode,
            url: '/old/$at',
            isRead: watched,
            isTrailer: episode == trailer,
          )
          ..place = at
          ..manga.value = db.mangas.getSync(id),
      );
    }
    return db.mangas.getSync(id)!..chapters.loadSync();
  });

  MManga lists(List<String> episodes) => MManga(
    chapters: [
      for (final name in episodes.reversed)
        MChapter(name: name, url: '/new/$name'),
    ],
  );

  Future<Map<String, bool>> move(
    WidgetTester tester,
    Manga title,
    MManga preview,
  ) async {
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (_, r, _) {
            ref = r;
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.runAsync(
      () => migrateLibraryItem(
        ref: ref,
        oldManga: title,
        selectedManga: MManga(name: title.name, link: '/new'),
        preview: preview,
        destinationSource: to,
      ),
    );
    return {
      for (final c in chapterRepository.getAllByMangaId(title.id))
        c.name!: c.isRead ?? false,
    };
  }

  testWidgets('a trailer passes nothing on, and what the new source leaves out '
      'of a show stays', (tester) async {
    final title = stored('Show', {
      'Episode 1': true,
      'Episode 2': true,
      'Episode 3 Preview': true,
    }, trailer: 'Episode 3 Preview');

    expect(
      await move(tester, title, lists(['Episode 1', 'Episode 2', 'Episode 3'])),
      {'Episode 1': true, 'Episode 2': true, 'Episode 3': false},
    );
    final moved = mangaRepository.getById(title.id!);
    expect(
      (moved.source, moved.description, moved.author, moved.artist),
      ('New', 'What it is about', 'Its author', 'Its artist'),
    );
    expect(moved.genre, ['Drama']);
    expect(moved.status, Status.ongoing);
  });

  testWidgets('the time spent stays where the new source has nothing of what '
      'was watched', (tester) async {
    final title = stored('Show', {'Episode 1': true});
    final watched = chapterRepository.getAllByMangaId(title.id).single;
    await tester.runAsync(
      () => historyRepository.readNow(title, watched, seconds: 90),
    );
    await move(tester, title, lists(['Making of']));
    expect(db.historys.countSync(), 0);
    final seconds = await tester.runAsync(() async {
      final before = await readingSeconds(ItemType.anime);
      await historyRepository.readNow(
        mangaRepository.getById(title.id!),
        chapterRepository.getAllByMangaId(title.id).single,
        seconds: 5,
      );
      return (before, await readingSeconds(ItemType.anime));
    });
    expect(seconds, (90, 95));
  });

  testWidgets("a variety show's issue is found by its date and part", (
    tester,
  ) async {
    final title = stored('密室大逃脱', {
      '20240301第1期上': true,
      '20240301第1期下': true,
      '20240308第2期上': false,
    });
    expect(await move(tester, title, lists(['第1期上', '第1期下', '第2期上', '第2期下'])), {
      '第1期上': true,
      '第1期下': true,
      '第2期上': false,
      '第2期下': false,
    });
  });

  test('what the new source lacks of what was watched is counted', () {
    final title = stored('Show', {
      'Episode 1': true,
      'Episode 2': true,
      'Episode 3': true,
      'Episode 4': false,
    });
    LeftBehind to_(List<String> episodes) =>
        leftBehind(title, to, lists(episodes));

    expect(to_(['Episode 1', 'Episode 2', 'Episode 3']), nothingLeftBehind);
    expect(to_(['Episode 1', 'Episode 3']), (marks: 0, read: 1, place: false));
    expect(to_(['Episode 1']), (marks: 0, read: 2, place: true));
  });

  test('two languages of one source are moved apart', () {
    final titles = [
      stored('One', const {}),
      stored('Two', const {}, lang: 'zh'),
      stored('Three', const {}),
    ];
    final groups = buildMassMigrationSourceGroups(
      itemType: ItemType.anime,
      selectedMangas: titles,
    );
    expect(
      {for (final g in groups) g.lang: g.items.map((m) => m.name).toList()},
      {
        'en': ['One', 'Three'],
        'zh': ['Two'],
      },
    );
  });
}
