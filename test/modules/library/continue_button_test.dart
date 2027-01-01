import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/widgets/continue_reader_button.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  testWidgets('Play opens the title when the next chapter is locked', (
    tester,
  ) async {
    final db = (await tester.runAsync(openTestDb))!;
    final manga = testManga(id: 1, itemType: ItemType.novel);
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      for (final (id, lock) in const [(1, null), (2, ChapterLock.purchase)]) {
        final row = Chapter(
          mangaId: 1,
          name: 'Chapter $id',
          url: '/$id',
          isRead: id == 1,
          locked: lock,
        )..id = id;
        row.manga.value = manga;
        db.chapters.putSync(row);
        row.manga.saveSync();
      }
    });
    final opened = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: ContinueReaderButton(entry: db.mangas.getSync(1)!, unread: 1),
          ),
        ),
        for (final path in ['/manga-reader/detail', '/novelReaderView'])
          GoRoute(
            path: path,
            builder: (_, _) {
              opened.add(path);
              return const SizedBox();
            },
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(child: testRouterApp(router)));
    await tester.tap(find.byType(ContinueReaderButton));
    await pumpUntil(tester, () => opened.isNotEmpty, what: 'a page');
    expect(opened.toSet(), {'/manga-reader/detail'});
    await unmountAndClose(tester, db);
  });
}
