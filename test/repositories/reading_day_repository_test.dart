import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';

import '../support/test_db.dart';
import '../support/titles.dart';

void main() {
  setUp(openTestDb);

  test('the days of a torrent, which has no address, follow it by its name, '
      "and no other torrent's", () {
    isar.writeTxnSync(() {
      isar.readingDays.putAllSync([
        for (final name in ['Show S01', 'Another'])
          ReadingDay(
            day: 20261225,
            itemType: ItemType.anime,
            name: name,
            source: 'torrent',
            link: '',
            own: true,
          ),
      ]);
      readingDayRepository.followTitleSync((
        name: 'Show S01',
        source: 'torrent',
        lang: '',
        link: '',
      ), testManga(id: 1, name: 'Show', itemType: ItemType.anime));
    });
    expect(
      [for (final d in readingDayRepository.getAll()) (d.name, d.source)],
      [('Show', 'Demo'), ('Another', 'torrent')],
    );
  });
}
