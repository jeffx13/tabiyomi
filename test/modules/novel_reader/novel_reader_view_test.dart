import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/novel_reader/novel_reader_view.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_bottom_bar.dart';
import 'package:mangayomi/modules/novel_reader/widgets/novel_reader_settings_sheet.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:mangayomi/services/keep_awake.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_window.dart';
import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

import 'package:shiori/shiori.dart';

Future<Isar> open(WidgetTester tester, {bool downloadedOnly = false}) async {
  late Isar isar;
  FlutterSecureStorage.setMockInitialValues({});
  debugPlatformOverride = TargetPlatform.windows;
  final keepAwake = KeepAwake.apply;
  KeepAwake.apply = (_) async {};
  addTearDown(() {
    debugPlatformOverride = null;
    KeepAwake.apply = keepAwake;
  });
  FakeWindow.install();
  useScreen(tester, const Size(1000, 600));
  await tester.runAsync(() async {
    final db = isar = await openTestDb();
    final manga = testManga(
      id: 1,
      name: 'Title',
      itemType: ItemType.novel,
      link: '/title',
      sourceId: 1,
      favorite: false,
    );
    await db.writeTxn(() async {
      if (downloadedOnly) {
        await db.settings.put(Settings()..downloadedOnlyMode = true);
      }
      await db.mangas.put(manga);
      for (final id in [2, 1]) {
        final chapter = Chapter(mangaId: 1, name: 'Chapter $id', url: '/$id')
          ..id = id;
        await db.chapters.put(chapter);
        chapter.manga.value = manga;
        await chapter.manga.save();
      }
    });
  });
  final html = '<p>The lantern swung above the door all night.</p>' * 40;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        getHtmlContentProvider.overrideWith((_, _) async => (html, null)),
      ],
      child: testRouterApp(
        GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const NovelReaderView(chapterId: 1),
            ),
            GoRoute(
              path: '/novelReaderView',
              builder: (_, state) => Text('chapter ${state.extra}'),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  return isar;
}

void main() {
  testWidgets('a resized window moves the end page, not the bars', (
    tester,
  ) async {
    final isar = await open(tester);

    Finder endPage(double height) => find.byWidgetPredicate(
      (w) => w is SizedBox && ((w.height ?? 0) - height).abs() < 0.1,
      skipOffstage: false,
    );
    Future<void> showEnd() async {
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
    }

    await showEnd();
    expect(endPage(420), findsOneWidget);
    final bar = tester.widget(find.byType(NovelBottomBar));

    tester.view.physicalSize = const Size(1000, 700);
    await tester.pumpAndSettle();
    await showEnd();
    expect(endPage(490), findsOneWidget);
    expect(tester.widget(find.byType(NovelBottomBar)), same(bar));

    await unmountAndClose(tester, isar);
  });

  testWidgets('a step on from the page after a chapter opens the next one, as '
      'that page says', (tester) async {
    final isar = await open(tester);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('chapter 2'), findsOneWidget);
    await unmountAndClose(tester, isar);
  });

  testWidgets('the settings show the reading mode picked, back from another '
      'tab', (tester) async {
    final isar = await open(tester);
    await tester.tapAt(const Offset(500, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings').first);
    await tester.pumpAndSettle();
    ReaderSettingsTab shown() => tester.widget(find.byType(ReaderSettingsTab));
    final mode = shown().currentReaderMode!;
    final other = find.byIcon(
      mode.isContinuous
          ? Symbols.auto_stories_rounded
          : Symbols.swap_vert_rounded,
    );
    await tester.ensureVisible(other);
    await tester.pumpAndSettle();
    await tester.tap(other);
    await tester.pumpAndSettle();
    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderSettingsTab), findsNothing);
    await tester.tap(find.text('Reader'));
    await tester.pumpAndSettle();
    expect(shown().currentReaderMode!.isContinuous, !mode.isContinuous);
    await unmountAndClose(tester, isar);
  });

  testWidgets('with Downloaded only on, the next chapter follows once its '
      'download ends', (tester) async {
    final isar = await open(tester, downloadedOnly: true);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final held = find.text('No more downloaded chapters');
    expect(held, findsOneWidget);
    await handOverQueue(tester);
    isar.writeTxnSync(
      () => isar.downloads.putSync(
        Download(
          id: 2,
          succeeded: 1,
          failed: 0,
          total: 1,
          isDownload: true,
          isStartDownload: false,
        ),
      ),
    );
    await pumpUntil(tester, () => held.evaluate().isEmpty);
    await pumpFrames(tester, 5);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('chapter 2'), findsOneWidget);
    await unmountAndClose(tester, isar);
  });

  testWidgets('a place scrolled to is saved once the text lies still, as a '
      'window closed leaves no time for it', (tester) async {
    final isar = await open(tester);
    String? saved() => isar.chapters.getSync(1)!.lastPageRead;
    final before = saved();
    isar.writeTxnSync(
      () =>
          isar.chapters.putSync(isar.chapters.getSync(1)!..isBookmarked = true),
    );
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(200);
    await tester.pump(const Duration(seconds: 5));
    await pumpUntil(tester, () => saved() != before);
    expect(isar.chapters.getSync(1)!.isBookmarked, isTrue);

    await unmountAndClose(tester, isar);
  });
}
