import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/book_reader/story/story_summaries.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/restore_repository.dart';
import 'package:mangayomi/services/synopsis_translations.dart';
import 'package:mangayomi/title_memory.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../support/pump_until.dart';
import '../support/test_db.dart';
import '../support/test_paths.dart';
import '../support/titles.dart';

void main() {
  test('what is kept of a title goes with it, for its number may be '
      "another's next", () async {
    useTestFolders();
    final db = await openTestDb();
    final titles = [
      for (final id in [1, 12]) testManga(id: id, name: 'Title $id'),
    ];
    db.writeTxnSync(() => db.mangas.putAllSync(titles));
    await loadTitleMemory();
    for (final id in [1, 12]) {
      final picks = SeriesPicks.of(id)..quality = '720p $id';
      await picks.keepSubtitle(
        id,
        'WEBVTT'.codeUnits,
        SubtitleTrack.uri('https://subs.test/$id.vtt'),
      );
      await StorySummaries.keep('$id', 'en', (
        section: 0,
        offset: 1,
        text: 'So far.',
      ));
      await synopsisTranslations.keep(id, (
        source: 'a',
        target: 'en',
        text: 'b',
        shown: true,
      ));
    }
    SeriesPicks.of(12).elsewhere = 1;
    final added = SeriesPicks.ofSource(1).addedSubtitle(1)!.id;

    await expectLater(
      mangaRepository.writeTransaction(() {
        mangaRepository.wipeManga(titles.first);
        throw StateError('full');
      }),
      throwsStateError,
    );
    await pumpEventQueue(times: 200);
    expect(SeriesPicks.ofSource(1).quality, '720p 1');
    expect(File(added).existsSync(), isTrue);

    final story = File(
      p.join(
        (await getApplicationSupportDirectory()).path,
        'story',
        '1-en.json',
      ),
    );
    final held = story.openSync();
    await mangaRepository.wipeMangas([titles.first]);
    await pumpEventQueue(times: 200);
    held.closeSync();
    await waitUntil(() => !story.existsSync());

    expect(File(added).existsSync(), isFalse);
    final kept = {
      for (final id in [1, 12])
        id: (
          SeriesPicks.ofSource(id).quality,
          SeriesPicks.ofSource(id).elsewhere,
          (await StorySummaries.of('$id', 'en'))?.text,
          (await synopsisTranslations.load(id))?.text,
        ),
    };
    expect(kept, {
      1: (null, null, null, null),
      12: ('720p 12', null, 'So far.', 'b'),
    });
  });

  test("a title from another app's backup takes over nothing of the one that "
      'had its number', () async {
    useTestFolders();
    final db = await openTestDb();
    Manga title(int id, String link) =>
        testManga(id: id, name: 'Title')..link = link;
    db.writeTxnSync(() {
      db.mangas.putAllSync([title(1, '/a'), title(2, '/b')]);
    });
    await loadTitleMemory();
    for (final id in [1, 2]) {
      SeriesPicks.of(id).quality = '720p $id';
    }

    await restoreRepository.run(() {
      restoreRepository.clearKindsSync({ItemType.manga});
      db.mangas.putAllSync([title(1, '/c'), title(2, '/b')]);
    });
    await pumpEventQueue();

    expect(SeriesPicks.ofSource(1).quality, isNull);
    expect(SeriesPicks.ofSource(2).quality, '720p 2');
  });
}
