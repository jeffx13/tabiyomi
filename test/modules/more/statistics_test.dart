import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations_en.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/statistics/statistics_screen.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';

void main() {
  late Isar db;
  setUp(() async => db = await openTestDb());

  void title(
    String name, {
    required bool favorite,
    required int chapters,
    required int read,
    required int seconds,
    Status status = Status.ongoing,
    bool downloaded = false,
  }) {
    final manga = Manga(
      source: 'Demo',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: null,
      lang: 'en',
      link: '/$name',
      name: name,
      status: status,
      description: '',
      sourceId: null,
      favorite: favorite,
    );
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      for (var i = 0; i < chapters; i++) {
        final chapter = Chapter(
          mangaId: manga.id,
          name: 'Chapter $i',
          isRead: i < read,
        )..manga.value = manga;
        db.chapters.putSync(chapter);
        if (i > 0) continue;
        db.historys.putSync(
          History(
            itemType: ItemType.manga,
            chapterId: chapter.id,
            mangaId: manga.id,
            date: '1',
            readingTimeSeconds: seconds,
          )..chapter.value = chapter,
        );
        if (!downloaded) continue;
        db.downloads.putSync(
          Download(
            id: chapter.id,
            succeeded: 1,
            failed: 0,
            total: 1,
            isDownload: true,
            isStartDownload: true,
          )..chapter.value = chapter,
        );
      }
    });
  }

  testWidgets("the figures are the library's, the total time everything's", (
    tester,
  ) async {
    for (final (name, read, seconds, downloaded) in [
      ('A', 4, 300, true),
      ('B', 4, 300, true),
      ('C', 2, 300, true),
      ('D', 0, 300, false),
      ('E', 0, 300, false),
    ]) {
      title(
        name,
        favorite: true,
        status: read == 4 ? Status.completed : Status.ongoing,
        chapters: name.compareTo('D') < 0 ? 4 : 3,
        read: read,
        seconds: seconds,
        downloaded: downloaded,
      );
    }
    title('Tried', favorite: false, chapters: 4, read: 4, seconds: 2100);
    useScreen(tester, const Size(600, 2000));
    await tester.pumpWidget(
      ProviderScope(child: testApp(const StatisticsScreen())),
    );
    await tester.tap(find.text('Manga'));
    await pumpUntil(tester, () => find.text('1 h').evaluate().isNotEmpty);

    List<String?> beside(String label, Type box) => [
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find
              .ancestor(of: find.text(label).first, matching: find.byType(box))
              .first,
          matching: find.byType(Text),
        ),
      ))
        if (text.data != label) text.data,
    ];

    final l10n = AppLocalizationsEn();
    for (final (label, figure) in [
      (l10n.in_library, '5'),
      (l10n.tracker_status_completed, '2'),
      (l10n.completion_rate, '40%'),
      (l10n.total, '18'),
      (l10n.read_count, '10'),
      (l10n.unread, '8'),
      (l10n.downloaded, '3'),
    ]) {
      expect(beside(label, Column), contains(figure), reason: label);
    }
    expect(beside(l10n.read_percentage, Row), ['56%']);
    expect(find.text('3.6'), findsOneWidget);
    expect(find.text('1 h'), findsOneWidget);
    expect(find.text('5 min'), findsOneWidget);
  });
}
