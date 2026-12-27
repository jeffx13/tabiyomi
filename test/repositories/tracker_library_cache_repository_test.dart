import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/repositories/tracker_library_cache_repository.dart';

import '../support/test_db.dart';

void main() {
  setUp(openTestDb);
  final kept = trackerLibraryCacheRepository;
  final own = ownListsOf(2);

  test(
    'a shelf reads back every field it was kept with, the last ones',
    () async {
      await kept.put('${own}anime-watching', [TrackSearch(title: 'Old')]);
      await kept.put('${own}anime-watching', [
        TrackSearch(
          mediaId: 42,
          syncId: 2,
          title: 'Title',
          lastChapterRead: 3,
          totalChapter: 12,
          aired: 5,
          score: 8.5,
          status: 'watching',
          trackingUrl: 'https://tracker/42',
          coverUrl: 'https://tracker/42.jpg',
          summary: 'Summary',
          publishingStatus: 'Airing',
          publishingType: 'TV',
          startDate: '2026-01-01',
        ),
      ]);

      final track = kept.find('${own}anime-watching')!.tracks.single;
      expect(
        (track.mediaId, track.title, track.lastChapterRead, track.aired),
        (42, 'Title', 3, 5),
      );
      expect(
        (track.score, track.summary, track.publishingType, track.startDate),
        (8.5, 'Summary', 'TV', '2026-01-01'),
      );
    },
  );

  test("a change to a person's list has their lists at that tracker asked for "
      'again; signing out forgets all of the tracker', () async {
    const ranked = '2-anime-sort: TRENDING_DESC';
    final other = '${ownListsOf(3)}anime-watching';
    final mine = ['${own}anime-watching', '${own}manga-reading'];
    for (final key in [...mine, ranked, other]) {
      await kept.put(key, [TrackSearch(title: key)]);
    }
    Set<String> due() => {
      for (final key in [...mine, ranked, other])
        if (kept.find(key) case final found? when found.due) key,
    };

    await kept.expireOwnLists(2);
    expect(due(), mine.toSet());
    expect(kept.find(mine.first)!.tracks.single.title, mine.first);
    expect(kept.find(mine.first)!.savedAt.isAfter(DateTime(2020)), isTrue);

    await kept.expire([ranked, 'never kept']);
    expect(due(), {...mine, ranked});

    await kept.deleteByTracker(2);
    expect(
      [
        for (final key in [...mine, ranked, other]) kept.find(key) == null,
      ],
      [true, true, true, false],
    );
  });
}
