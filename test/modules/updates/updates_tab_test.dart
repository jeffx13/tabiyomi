import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/chapter_lock.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/updates/providers/updates_last_seen_provider.dart';
import 'package:mangayomi/modules/updates/updates_tab.dart';
import 'package:mangayomi/modules/updates/widgets/series_updates.dart';
import 'package:mangayomi/modules/updates/widgets/update_chapter_list_tile_widget.dart';
import 'package:mangayomi/modules/widgets/locked_row.dart';
import 'package:mangayomi/modules/activity/activity_part.dart';
import 'package:mangayomi/modules/activity/activity_screen.dart';
import 'package:mangayomi/modules/main_view/widgets/kind_titles.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:shiori/shiori.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  test('a missing cover is drawn without a request', () {
    expect(toImgUrl(''), startsWith('data:image/png;base64,'));
    expect(toImgUrl('https://a.test/c.jpg'), 'https://a.test/c.jpg');
  });

  late Isar db;

  setUpAll(() async {
    db = await openTestDb();
    final manga = Manga(
      source: 'Demo',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: null,
      lang: 'en',
      link: '/series',
      name: 'Coverless',
      status: Status.ongoing,
      description: '',
      sourceId: null,
      favorite: true,
    );
    await db.writeTxn(() async {
      await db.mangas.put(manga);
      final chapter = Chapter(mangaId: manga.id, name: 'Chapter 1');
      await db.chapters.put(chapter);
      chapter.manga.value = manga;
      await chapter.manga.save();
      final update = Update(
        mangaId: manga.id,
        chapterName: chapter.name,
        date: '${DateTime.now().millisecondsSinceEpoch}',
      );
      await db.updates.put(update);
      update.chapter.value = chapter;
      await update.chapter.save();
    });
  });

  testWidgets('lists a new chapter of a series with no cover', (tester) async {
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        child: testRouterApp(
          GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) =>
                    const ActivityScreen(part: ActivityPart.updates),
              ),
            ],
          ),
          theme: testTheme(brightness: Brightness.dark),
        ),
      ),
    );
    await pumpUntil(tester, () => find.text('Coverless').evaluate().isNotEmpty);
    expect(tester.takeException(), isNull);
    expect(find.text('Coverless'), findsOneWidget);

    final downloadAll = find.text('Download all');
    expect(downloadAll, findsNothing);
    db.writeTxnSync(
      () => db.sources.putSync(
        Source(name: 'Demo', lang: 'en', isAdded: true, isActive: true),
      ),
    );
    await pumpUntil(tester, () => downloadAll.evaluate().isNotEmpty);
    db.writeTxnSync(
      () => db.chapters.putSync(db.chapters.getSync(1)!..isRead = true),
    );
    await pumpUntil(tester, () => downloadAll.evaluate().isEmpty);

    Future<void> rest() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    bool? isRead() => db.chapters.getSync(1)!.isRead;
    await tester.longPress(find.text('Coverless'));
    await rest();
    await tester.tap(find.byTooltip('Mark as unread'));
    await pumpUntil(tester, () => isRead() == false);
    await pumpUntil(tester, () => downloadAll.evaluate().isNotEmpty);
    await rest();
    await tester.tap(find.text('Undo').hitTestable());
    await pumpUntil(tester, () => isRead() == true);
    await pumpUntil(tester, () => downloadAll.evaluate().isEmpty);

    await tester.longPress(find.text('Coverless'));
    await rest();
    await tester.tap(find.text('Bookmark'));
    await pumpUntil(tester, () => db.chapters.getSync(1)!.isBookmarked!);
    await rest();
    await tester.longPress(find.text('Coverless'));
    await rest();
    expect(find.text('Remove bookmark'), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await rest();
    expect(find.text('Coverless'), findsNothing);
    await tester.tap(find.text('Undo').hitTestable());
    await pumpUntil(tester, () => find.text('Coverless').evaluate().isNotEmpty);
    expect(db.updates.countSync(), 1);
    await rest();

    void lock(ChapterLock? locked) => db.writeTxnSync(
      () => db.chapters.putSync(db.chapters.getSync(1)!..locked = locked),
    );
    final activity = tester.state<UpdateTabState>(find.byType(UpdateTab).first);
    lock(ChapterLock.purchase);
    activity.selectAll();
    expect(activity.selected, isEmpty);
    lock(null);
    activity.selectAll();
    expect(activity.selected, {1});
    activity.clearSelection();
    await rest();

    updatesKindAsked.value = ItemType.anime;
    await tester.pump();
    expect(
      tester.widget<KindTitles>(find.byType(KindTitles)).selected,
      ItemType.anime,
    );
    expect(updatesKindAsked.value, isNull);
    await unmountAndClose(tester, db);
  });

  testWidgets('a row says what is locked: what a tap reads, and the new one', (
    tester,
  ) async {
    final db = (await tester.runAsync(openTestDb))!;
    final manga = testManga(id: 1);
    Chapter chapter(int id, {ChapterLock? locked}) =>
        Chapter(id: id, mangaId: 1, name: 'Chapter $id', locked: locked);
    final open = chapter(90);
    final sold = chapter(100, locked: ChapterLock.purchase);
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Column(
            children: [
              UpdateChapterListTileWidget(
                chapter: sold,
                manga: manga,
                opens: open,
              ),
              UpdateChapterListTileWidget(
                chapter: open,
                manga: manga,
                opens: sold,
              ),
              SeriesUpdatesTile(
                manga: manga,
                chapters: [
                  sold,
                  chapter(99, locked: ChapterLock.purchase),
                ],
                opens: sold,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final rows = tester
        .widgetList<ShioriListRow>(find.byType(ShioriListRow))
        .toList();
    expect(
      [for (final row in rows) (row.subtitle, row.onTap != null)],
      [
        ('Chapter 100 · next: Chapter 90', true),
        ('Chapter 90 · next: Chapter 100 · Buy separately', false),
        ('2 new · next: Chapter 100 · Buy separately', false),
      ],
    );
    expect(find.byType(LockMark), findsOneWidget);
    await unmountAndClose(tester, db);
  });

  testWidgets('what is locked is never picked, alone or with its series', (
    tester,
  ) async {
    final db = (await tester.runAsync(openTestDb))!;
    final manga = testManga(id: 1);
    Chapter chapter(int id, {ChapterLock? locked}) =>
        Chapter(id: id, mangaId: 1, name: 'Chapter $id', locked: locked);
    final open = chapter(90);
    final sold = chapter(100, locked: ChapterLock.purchase);
    final asked = <List<int>>[];
    Future<List<ShioriListRow>> rows(Set<int> picked) async {
      final picks = UpdatePicks(picked, (ids) => asked.add([...ids]));
      await tester.pumpWidget(
        ProviderScope(
          child: testApp(
            Column(
              children: [
                UpdateChapterListTileWidget(
                  chapter: sold,
                  manga: manga,
                  opens: open,
                  picks: picks,
                ),
                for (final chapters in [
                  [sold, open],
                  [sold],
                ])
                  SeriesUpdatesTile(
                    manga: manga,
                    chapters: chapters,
                    opens: open,
                    picks: picks,
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      return tester
          .widgetList<ShioriListRow>(find.byType(ShioriListRow))
          .toList();
    }

    final [alone, mixed, locked] = await rows({});
    expect((alone.onLongPress, alone.onSecondaryTap), (null, null));
    expect((locked.onLongPress, locked.onSecondaryTap), (null, null));
    mixed.onLongPress!();
    expect(asked, [
      [90],
    ]);

    final picking = await rows({90});
    expect([for (final row in picking) row.selected], [false, true, false]);
    expect(
      [for (final row in picking) row.onTap != null],
      [false, true, false],
    );
    await unmountAndClose(tester, db);
  });
}
