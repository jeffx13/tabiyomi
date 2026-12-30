import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/modules/title/widgets/catch_up_line.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  testWidgets('a title offers what its tracker has read, until declined or '
      'the tracker goes further', (tester) async {
    await tester.runAsync(openTestDb);
    final manga = testManga(id: 1);
    final link = Track(
      id: 1,
      mangaId: 1,
      syncId: 2,
      itemType: manga.itemType,
      status: TrackStatus.reading,
      lastChapterRead: 3,
    );
    isar.writeTxnSync(() {
      isar.mangas.putSync(manga);
      for (var i = 1; i <= 5; i++) {
        final chapter = Chapter(mangaId: 1, name: 'Chapter $i')
          ..isRead = i == 1
          ..manga.value = manga;
        isar.chapters.putSync(chapter);
        chapter.manga.saveSync();
      }
      isar.tracks.putSync(link);
    });
    Future<void> shows(String said) async {
      await pumpUntil(
        tester,
        () => find.text(said).evaluate().isNotEmpty,
        what: said,
      );
      await tester.pumpAndSettle();
    }

    Future<void> isGone(String said) => pumpUntil(
      tester,
      () => find.text(said).evaluate().isEmpty,
      what: '$said to go',
    );

    await tester.pumpWidget(
      ProviderScope(
        child: testApp(Scaffold(body: CatchUpLine(manga: manga))),
      ),
    );
    await shows('AniList is at 3');
    await tester.tap(find.byTooltip('Dismiss'));
    await isGone('AniList is at 3');

    isar.writeTxnSync(
      () => isar.tracks.putSync(isar.tracks.getSync(1)!..lastChapterRead = 4),
    );
    await shows('AniList is at 4');
    await tester.tap(find.text('Mark 2–4 as read'));
    await isGone('AniList is at 4');
    expect(isar.chapters.filter().isReadEqualTo(true).countSync(), 4);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    await unmountAndClose(tester, isar);
  });
}
