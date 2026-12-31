import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/history/history_tab.dart';
import 'package:mangayomi/modules/history/providers/isar_providers.dart';
import 'package:mangayomi/modules/updates/updates_tab.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  Widget host(Widget child, [dynamic overrides]) {
    final app = testApp(Scaffold(body: child));
    return overrides == null
        ? ProviderScope(child: app)
        : ProviderScope(overrides: overrides, child: app);
  }

  setUp(openTestDb);

  Chapter orphanChapter() {
    final chapter = Chapter(mangaId: 999, name: 'Chapter 1', dateUpload: '0');
    isar.writeTxnSync(() => isar.chapters.putSync(chapter));
    return chapter;
  }

  testWidgets('updates: a chapter whose series is gone', (tester) async {
    final chapter = orphanChapter();
    final update = Update(mangaId: 999, chapterName: 'Chapter 1', date: '0');
    update.chapter.value = chapter;
    isar.writeTxnSync(() {
      isar.updates.putSync(update);
      update.chapter.saveSync();
    });
    await tester.pumpWidget(
      host(
        UpdateTab(kinds: const [ItemType.manga], query: '', onRefresh: () {}),
        [
          getAllUpdateStreamProvider(
            itemType: ItemType.manga,
            search: '',
          ).overrideWith((ref) => Stream.value([update])),
        ],
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await unmountAndClose(tester, isar);
  });

  testWidgets('history: a chapter or a series that is gone', (tester) async {
    final orphan = orphanChapter();
    isar.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Still here');
      isar.mangas.putSync(manga);
      final chapter = Chapter(mangaId: 1, name: 'Chapter 7', dateUpload: '0')
        ..manga.value = manga;
      isar.chapters.putSync(chapter);
      chapter.manga.saveSync();
      for (final id in [chapter.id, orphan.id, 12345]) {
        final entry = History(
          mangaId: 1,
          chapterId: id,
          date: '0',
          itemType: ItemType.manga,
        )..chapter.value = chapter;
        isar.historys.putSync(entry);
        entry.chapter.saveSync();
      }
    });
    await tester.pumpWidget(
      host(const HistoryTab(kinds: [ItemType.manga], query: '')),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Still here'), findsOneWidget);
    await unmountAndClose(tester, isar);
  });

  testWidgets('history says when sync has not worked for a day', (
    tester,
  ) async {
    void failingSince(Duration ago) => isar.writeTxnSync(
      () => isar.syncPreferences.putSync(
        SyncPreference(
          syncId: 1,
          server: SyncPreference.thisDeviceHost,
          syncOn: true,
        )..failingSince = DateTime.now().subtract(ago).millisecondsSinceEpoch,
      ),
    );
    final line = find.textContaining("Sync hasn't worked since");

    for (final (ago, said) in [
      (const Duration(hours: 2), findsNothing),
      (const Duration(hours: 30), findsOneWidget),
    ]) {
      failingSince(ago);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        host(const HistoryTab(kinds: [ItemType.manga], query: '')),
      );
      await tester.pump();
      expect(line, said);
      expect(find.byType(RefreshIndicator), findsOneWidget);
    }
    await unmountAndClose(tester, isar);
  });
}
