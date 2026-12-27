import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/player/widgets/other_sources.dart';
import 'package:mangayomi/modules/player/widgets/picture_panel.dart';
import 'package:mangayomi/modules/player/widgets/show_picker.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/search.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  late Isar db;
  late Directory directory;
  setUp(() async {
    db = await openTestDb();
    directory = Directory.systemTemp.createTempSync('picks');
    addTearDown(() => directory.deleteSync(recursive: true));
    await SeriesPicks.load(File('${directory.path}/picks.json'));
  });

  Chapter? opened;

  Future<void> seed(WidgetTester tester) async {
    opened = null;
    useScreen(tester, const Size(400, 900));
    final show = testManga(
      id: 1,
      name: 'Some Show',
      itemType: ItemType.anime,
      sourceId: 1,
    );
    db.writeTxnSync(() {
      for (final (i, name) in ['Demo', 'Other'].indexed) {
        db.sources.putSync(
          Source(
            id: i + 1,
            name: name,
            lang: 'en',
            isAdded: true,
            itemType: ItemType.anime,
          ),
        );
      }
      db.mangas.putSync(show);
      final episode = Chapter(id: 1, mangaId: 1, name: 'Episode 2', url: '/2')
        ..manga.value = show;
      db.chapters.putSync(episode);
      episode.manga.saveSync();
    });
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          searchProvider.overrideWith(
            (ref, args) async => MPages(
              list: [
                if (args.query == 'andere') ...[
                  MManga(name: 'Andere Serie', link: '/right'),
                  MManga(name: 'Andere Serie Mini', link: '/mini'),
                ],
              ],
            ),
          ),
          getDetailProvider.overrideWith(
            (ref, args) async => MManga(
              link: args.url,
              chapters: [
                for (var n = args.url == '/mini' ? 1 : 2; n > 0; n--)
                  MChapter(name: 'Episode $n', url: '${args.url}/$n'),
              ],
            ),
          ),
        ],
        child: testApp(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPicturePanel(
                  context,
                  room: ValueNotifier(PanelRoom.zero),
                  child: OtherSources(
                    episode: opened ?? db.chapters.getSync(1)!,
                    failed: false,
                    at: () => Duration.zero,
                    onOpen: (episode) => opened = episode,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> answered(WidgetTester tester) => pumpUntil(
    tester,
    () => find.byType(ShioriLoading).evaluate().isEmpty,
    what: 'the source to have answered',
  );

  Future<void> moved(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('Open'));
    await moved(tester);
    await answered(tester);
  }

  Future<void> look(WidgetTester tester) async {
    await tester.tap(find.text('Choose'));
    await moved(tester);
    expect(find.text('No results'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'andere');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await answered(tester);
  }

  Future<void> pick(WidgetTester tester, String title) async {
    await tester.tap(find.widgetWithText(ShowRow, title));
    await pumpUntil(tester, () => opened != null, what: 'the episode');
    await moved(tester);
  }

  Manga titleAt(String link) =>
      db.mangas.filter().linkEqualTo(link).findFirstSync()!;

  testWidgets('a title under another name is picked by hand, plays, and is '
      'known the next time', (tester) async {
    await seed(tester);
    await open(tester);
    expect(find.text('Not found'), findsOneWidget);
    await look(tester);
    await pick(tester, 'Andere Serie');
    expect(
      (opened!.name, opened!.mangaId),
      ('Episode 2', titleAt('/right').id),
    );
    expect(titleAt('/right').standsFor, 1);
    expect(SeriesPicks.of(1).elsewhere, titleAt('/right').id);

    opened = null;
    await open(tester);
    expect(find.text('Has episode 2'), findsOneWidget);
    expect(find.text('Andere Serie'), findsOneWidget);
    await tester.tap(find.text('Has episode 2'));
    await pumpUntil(tester, () => opened != null, what: 'the episode at once');

    db.writeTxnSync(
      () => db.mangas.putSync(titleAt('/right')..favorite = true),
    );
    opened = null;
    await open(tester);
    expect(find.text('Has episode 2'), findsOneWidget);
    await unmountAndClose(tester, db);
  });

  testWidgets('one without the episode says so, and can be given up', (
    tester,
  ) async {
    await seed(tester);
    await open(tester);
    await look(tester);
    await tester.tap(find.text('Andere Serie Mini'));
    await pumpUntil(
      tester,
      () => find.text('No episode 2').evaluate().isNotEmpty,
      what: 'the word that it is not there',
    );
    expect(opened, isNull);
    await tester.tap(find.byType(BackButtonIcon));
    await moved(tester);
    await answered(tester);
    expect(find.text('No episode 2'), findsOneWidget);
    expect(find.text('Andere Serie Mini'), findsOneWidget);

    await tester.tap(find.text('Choose'));
    await moved(tester);
    await tester.tap(find.text('Search automatically again'));
    await pumpUntil(
      tester,
      () => find.text('Not found').evaluate().isNotEmpty,
      what: 'the source without a title again',
    );
    expect(titleAt('/mini').standsFor, isNull);
    await unmountAndClose(tester, db);
  });

  testWidgets('what plays next follows another pick, and ends when it is given '
      'up', (tester) async {
    await seed(tester);
    await open(tester);
    await look(tester);
    await pick(tester, 'Andere Serie');

    opened = null;
    await open(tester);
    await tester.longPress(find.text('Other'));
    await moved(tester);
    await tester.enterText(find.byType(TextField), 'andere');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await answered(tester);
    await tester.tap(find.text('Andere Serie Mini'));
    await pumpUntil(
      tester,
      () => find.text('No episode 2').evaluate().isNotEmpty,
      what: 'the word that it is not there',
    );
    expect(titleAt('/right').standsFor, isNull);
    expect(SeriesPicks.of(1).elsewhere, titleAt('/mini').id);

    await pumpUntil(
      tester,
      () => find.text('Search automatically again').evaluate().isNotEmpty,
      what: 'the way back',
    );
    await tester.tap(find.text('Search automatically again'));
    await pumpUntil(
      tester,
      () => find.text('Not found').evaluate().isNotEmpty,
      what: 'the source without a title again',
    );
    expect(SeriesPicks.of(1).elsewhere, isNull);
    await unmountAndClose(tester, db);
  });

  test('a title of another source plays for one series at a time', () async {
    db.writeTxnSync(
      () => db.mangas.putAllSync([
        for (final id in [1, 2])
          testManga(id: id, name: 'Season $id', itemType: ItemType.anime),
        testManga(id: 3, source: 'Other', favorite: false),
      ]),
    );
    for (final season in [1, 2]) {
      await SeriesPicks.standIn(3, season);
      SeriesPicks.of(season).elsewhere = 3;
    }
    expect(SeriesPicks.of(1).elsewhere, isNull);
    expect(SeriesPicks.homeOf(3), 2);
    expect(db.mangas.getSync(3)!.standsFor, 2);
  });

  testWidgets('another title of the source that plays takes the place of the '
      'first, unless it lacks the episode', (tester) async {
    await seed(tester);
    await open(tester);
    await look(tester);
    await pick(tester, 'Andere Serie');

    await open(tester);
    await tester.tap(find.text('Playing now'));
    await moved(tester);
    await tester.enterText(find.byType(TextField), 'andere');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await answered(tester);
    expect(
      tester.widget<ShowRow>(find.widgetWithText(ShowRow, 'Andere Serie')),
      isA<ShowRow>().having((row) => row.chosen, 'chosen', isTrue),
    );
    await tester.tap(find.text('Andere Serie Mini'));
    await pumpUntil(
      tester,
      () => find.text('No episode 2').evaluate().isNotEmpty,
      what: 'the word that it is not there',
    );
    expect(titleAt('/right').standsFor, 1);
    expect(titleAt('/mini').standsFor, isNull);

    final playing = opened!;
    db.writeTxnSync(() {
      final mini = titleAt('/mini');
      final second = Chapter(mangaId: mini.id, name: 'Episode 2', url: '/m2')
        ..manga.value = mini;
      db.chapters.putSync(second);
      second.manga.saveSync();
    });
    await tester.tap(find.text('Andere Serie Mini'));
    await pumpUntil(
      tester,
      () => !identical(opened, playing),
      what: 'the episode of the other',
    );
    expect(opened!.mangaId, titleAt('/mini').id);
    expect(titleAt('/right').standsFor, isNull);
    expect(titleAt('/mini').standsFor, 1);
    await unmountAndClose(tester, db);
  });
}
