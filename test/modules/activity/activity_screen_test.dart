import 'dart:async';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/history_filters.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/modules/activity/activity_download.dart';
import 'package:mangayomi/modules/activity/activity_part.dart';
import 'package:mangayomi/modules/activity/activity_screen.dart';
import 'package:mangayomi/modules/activity/activity_selection.dart';
import 'package:mangayomi/modules/downloads/providers/download_provider.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/modules/history/history_feed.dart';
import 'package:mangayomi/modules/history/history_tab.dart';
import 'package:mangayomi/modules/history/providers/isar_providers.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/modules/updates/providers/new_updates_provider.dart';
import 'package:mangayomi/modules/updates/updates_tab.dart';
import 'package:mangayomi/modules/updates/widgets/updates_line.dart';
import 'package:mangayomi/providers/installed_sources_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/providers/show_updates_badge_state_provider.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/router/router.dart';
import 'package:mangayomi/services/sync_server.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/connectivity.dart';
import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void _chapters(Isar db, Manga manga, int first, int last, {int unread = 0}) {
  for (var n = first; n <= last; n++) {
    final chapter = Chapter(
      id: manga.id! * 1000 + n,
      mangaId: manga.id,
      name: 'Chapter $n',
      isRead: n < unread,
    )..manga.value = manga;
    db.chapters.putSync(chapter);
  }
}

final _now = DateTime.now().millisecondsSinceEpoch;

void _read(Isar db, Manga manga, int chapter, int ago) {
  db.historys.putSync(
    History(
      mangaId: manga.id,
      itemType: manga.itemType,
      chapterId: manga.id! * 1000 + chapter,
      date: '${_now - ago}',
    )..chapter.value = db.chapters.getSync(manga.id! * 1000 + chapter),
  );
}

/// No pumpAndSettle, the page beside needs real time and would hang it
Future<void> _rest(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _Server extends SyncServer {
  var syncs = 0;

  @override
  void build({required int syncId}) {}

  @override
  Future<bool> startSync(
    AppLocalizations? l10n,
    bool silent, {
    bool upload = false,
    bool download = false,
    bool bypassRestoreGuard = false,
  }) async {
    syncs++;
    return true;
  }
}

void main() {
  late Isar db;
  setUp(() async => db = await openTestDb());

  test('history is read a page at a time', () async {
    db.writeTxnSync(() {
      for (var i = 1; i <= historyPageSize + 50; i++) {
        final manga = testManga(id: i, name: 'Series $i');
        db.mangas.putSync(manga);
        _chapters(db, manga, 1, 1);
        _read(db, manga, 1, i);
      }
    });
    final first = readHistory(const [ItemType.manga]);
    expect(first.lines, hasLength(historyPageSize));
    expect(first.lines.first.manga.name, 'Series 1');
    expect(first.more, isTrue);
    final all = readHistory(const [ItemType.manga], count: 2 * historyPageSize);
    expect(all.lines, hasLength(historyPageSize + 50));
    expect(all.more, isFalse);
    expect(
      readHistory(const [ItemType.manga], search: 'es 150').lines,
      hasLength(1),
    );
    db.writeTxnSync(
      () => db.mangas.putSync(db.mangas.getSync(150)!..source = 'Last'),
    );
    final kept = readHistory(const [
      ItemType.manga,
    ], filters: const HistoryFilters(sources: {'Last'}));
    expect(kept.lines.single.manga.name, 'Series 150');
    expect(kept.more, isFalse);
    await db.close(deleteFromDisk: true);
  });

  test('a tap on new chapters reads the next unread one', () async {
    final begun = testManga(id: 1, name: 'Begun');
    final fresh = testManga(id: 2, name: 'Fresh');
    db.writeTxnSync(() {
      db.mangas.putAllSync([begun, fresh]);
      _chapters(db, begun, 1, 6, unread: 2);
      _chapters(db, fresh, 1, 6);
      _read(db, begun, 1, 0);
    });
    Chapter tapped(Manga manga) =>
        chapterToRead(db.mangas.getSync(manga.id!)!, [
          for (final n in [6, 5]) db.chapters.getSync(manga.id! * 1000 + n)!,
        ], incognito: false);
    expect(tapped(begun).name, 'Chapter 2');
    expect(tapped(fresh).name, 'Chapter 5');
    await db.close(deleteFromDisk: true);
  });

  test('a search that finds no title finds no update', () async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series 1');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 1);
      db.updates.putSync(
        Update(mangaId: 1, chapterName: 'Chapter 1', date: '100')
          ..chapter.value = db.chapters.getSync(1001),
      );
    });
    final container = ProviderContainer();
    Future<List<Update>> found(String search) {
      final updates = getAllUpdateStreamProvider(
        itemType: ItemType.manga,
        search: search,
      );
      container.listen(updates, (_, _) {});
      return container.read(updates.future);
    }

    expect(await found('series'), hasLength(1));
    expect(await found('chapter'), isEmpty);
    container.dispose();
    await db.close(deleteFromDisk: true);
  });

  testWidgets('what is new stands on top, of every kind, until it was looked '
      'at', (tester) async {
    void found(int id, String name, ItemType kind, int chapters, int ago) {
      final manga = testManga(id: id, name: name, itemType: kind);
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, chapters);
      for (var n = 1; n <= chapters; n++) {
        db.updates.putSync(
          Update(
            mangaId: id,
            chapterName: 'Chapter $n',
            date: '${_now - ago - n}',
          )..chapter.value = db.chapters.getSync(id * 1000 + n),
        );
      }
    }

    const hour = 3600000;
    db.writeTxnSync(() {
      db.settings.putSync(Settings()..updatesLastSeenAt = _now - 9 * hour);
      found(1, 'Known', ItemType.manga, 2, 200 * hour);
      found(2, 'Show', ItemType.anime, 1, hour);
      found(3, 'Book', ItemType.novel, 3, 2 * hour);
      db.chapters.putSync(db.chapters.getSync(3001)!..isRead = true);
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerCurrentLocationStateProvider.overrideWith(_Location.new),
        ],
        child: testApp(
          navigatorKey: navigatorKey,
          const ActivityScreen(part: ActivityPart.updates),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ActivityScreen)),
    );
    final location = container.read(
      routerCurrentLocationStateProvider.notifier,
    ) as _Location;
    container.listen(updatesBadgeProvider, (_, _) {});
    int news() => container.read(updatesBadgeProvider);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;

    await pumpUntil(tester, () => news() > 0, what: 'the news');
    container.read(activityKindProvider.notifier).show(ItemType.manga);
    location.go('/updates');
    await pumpUntil(
      tester,
      () => find.text('Book').evaluate().isNotEmpty,
      what: 'every kind',
    );
    expect(container.read(activityKindProvider), isNull);
    expect(top('NEW'), lessThan(top('Show')));
    expect(top('Show'), lessThan(top('Book')));
    expect(top('Book'), lessThan(top('Known')));
    expect(find.text('Novel · 2 new · next: Chapter 2'), findsOneWidget);
    expect(find.text('Manga · 2 unread · next: Chapter 1'), findsOneWidget);
    expect(news(), 3);

    location.go('/manga-reader/detail');
    await _rest(tester);
    location.go('/updates');
    await _rest(tester);
    expect(news(), 3);

    await tester.tap(find.text('Clear all'));
    await _rest(tester);
    expect(news(), 0);
    expect(find.text('NEW'), findsNothing);
    expect(find.text('Novel · 2 unread · next: Chapter 2'), findsOneWidget);
    await tester.tap(find.text('Undo').hitTestable());
    await _rest(tester);
    expect(news(), 3);
    expect(find.text('NEW'), findsOneWidget);

    container.read(showUpdatesBadgeStateProvider.notifier).set(false);
    await _rest(tester);
    expect(news(), 0);
    await tester.tap(find.text('Clear all'));
    await _rest(tester);
    expect(find.text('3 cleared'), findsOneWidget);
    await tester.tap(find.text('Undo').hitTestable());
    await _rest(tester);
    container.read(showUpdatesBadgeStateProvider.notifier).set(true);
    await _rest(tester);
    expect(news(), 3);

    location.go('/MangaLibrary');
    await _rest(tester);
    expect(news(), 0);
    expect(db.chapters.getSync(2001)!.isRead, isFalse);
    await unmountAndClose(tester, db);
  });

  testWidgets('back from the page beside it, Updates has nothing new', (
    tester,
  ) async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 1);
      db.updates.putSync(
        Update(mangaId: 1, chapterName: 'Chapter 1', date: '$_now')
          ..chapter.value = db.chapters.getSync(1001),
      );
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          const ActivityScreen(part: ActivityPart.updates, pushed: true),
        ),
      ),
    );
    final news = find.text('NEW');
    await pumpUntil(tester, () => news.evaluate().isNotEmpty, what: 'New');
    await tester.tap(find.text('History'));
    await tester.pump();
    expect(news, findsOneWidget, reason: 'still in sight');
    await _rest(tester);
    await tester.tap(find.text('Updates'));
    await _rest(tester);
    expect(find.text('Series'), findsOneWidget);
    expect(news, findsNothing);
    await unmountAndClose(tester, db);
  });

  testWidgets('one kind, or what is unfinished, narrows History', (
    tester,
  ) async {
    db.writeTxnSync(() {
      for (final (id, name, kind) in [
        (1, 'Comic', ItemType.manga),
        (2, 'Show', ItemType.anime),
      ]) {
        final manga = testManga(id: id, name: name, itemType: kind);
        db.mangas.putSync(manga);
        _chapters(db, manga, 1, 1, unread: id == 1 ? 2 : 0);
        _read(db, manga, 1, id);
      }
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          const ActivityScreen(part: ActivityPart.history, pushed: true),
        ),
      ),
    );
    bool shown(String name) => find.text(name).evaluate().isNotEmpty;
    Future<void> tap(String chip) async {
      await tester.ensureVisible(find.text(chip));
      await tester.pump();
      await tester.tap(find.text(chip));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ActivityScreen)),
    );
    await pumpUntil(tester, () => shown('Comic') && shown('Show'));

    await tap('Unfinished');
    await pumpUntil(tester, () => !shown('Comic'), what: 'the finished one');
    expect(shown('Show'), isTrue);
    await tap('Unfinished');
    await pumpUntil(tester, () => shown('Comic'));

    await tap('Manga');
    await pumpUntil(tester, () => !shown('Show'), what: 'the other kind');
    container.read(currentKindProvider.notifier).set(ItemType.novel);
    await _rest(tester);
    expect(container.read(activityKindProvider), ItemType.manga);
    expect(shown('Comic'), isTrue);
    await tap('Manga');
    await pumpUntil(tester, () => shown('Show'), what: 'all kinds');
    await unmountAndClose(tester, db);
  });

  testWidgets('Updates over a page that is no tab was looked at once closed', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold()),
        GoRoute(
          path: '/updates',
          builder: (_, _) =>
              const ActivityScreen(part: ActivityPart.updates, pushed: true),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(child: testRouterApp(router)));
    int seen() => db.settings.getSync(227)?.updatesLastSeenAt ?? 0;
    unawaited(router.push('/updates'));
    await pumpFrames(tester, 30);
    expect(seen(), 0);
    await tester.binding.handlePopRoute();
    await _rest(tester);
    expect(seen(), greaterThan(0));
    await unmountAndClose(tester, db);
  });

  testWidgets('back ends a search before it leaves the page', (tester) async {
    useScreen(tester, const Size(400, 860));
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold()),
        GoRoute(
          path: '/history',
          builder: (_, _) =>
              const ActivityScreen(part: ActivityPart.history, pushed: true),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(child: testRouterApp(router)));
    unawaited(router.push('/history'));
    await pumpFrames(tester, 30);
    await tester.tap(find.byIcon(Symbols.search_rounded));
    await pumpFrames(tester, 30);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(BackButtonIcon), findsOneWidget);

    await tester.binding.handlePopRoute();
    await pumpFrames(tester, 30);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(ActivityScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await pumpFrames(tester, 30);
    expect(find.byType(ActivityScreen), findsNothing);
    await unmountAndClose(tester, db);
  });

  testWidgets('history reads on as its end comes into sight', (tester) async {
    db.writeTxnSync(() {
      for (var i = 1; i <= historyPageSize + 20; i++) {
        final manga = testManga(id: i, name: 'Series $i');
        db.mangas.putSync(manga);
        _chapters(db, manga, 1, 1);
        _read(db, manga, 1, i);
      }
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          const Scaffold(
            body: HistoryTab(kinds: [ItemType.manga], query: ''),
          ),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Series ${historyPageSize + 20}'),
      600,
      maxScrolls: 40,
    );
    await unmountAndClose(tester, db);
  });

  testWidgets('what is selected beyond the lines in sight is marked too', (
    tester,
  ) async {
    db.writeTxnSync(() {
      for (var i = 1; i <= historyPageSize + 5; i++) {
        final manga = testManga(id: i, name: 'Series $i');
        db.mangas.putSync(manga);
        _chapters(db, manga, 1, 1, unread: 1);
        _read(db, manga, 1, i);
      }
    });
    final state = GlobalKey<HistoryTabState>();
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          navigatorKey: navigatorKey,
          Scaffold(
            body: HistoryTab(
              key: state,
              kinds: const [ItemType.manga],
              query: '',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final tab = state.currentState!..selectAll();
    final first = db.historys.where().findFirstSync()!;
    tab.toggle([first.id!]);
    expect(tab.selected, hasLength(historyPageSize + 4));
    tab.selectionActions(state.currentContext!).first.onPressed!();
    int unread() => db.chapters.filter().isReadEqualTo(false).countSync();
    await pumpUntil(tester, () => unread() == 1, what: 'all but one read');
    expect(db.chapters.getSync(first.chapterId!)!.isRead, isFalse);
    await tester.pump(const Duration(seconds: 12));
    await unmountAndClose(tester, db);
  });

  testWidgets('a swipe shows Delete, a tap on it removes the line', (
    tester,
  ) async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 2, unread: 2);
      _read(db, manga, 1, 0);
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        child: testRouterApp(
          GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => const ActivityScreen(
                  part: ActivityPart.history,
                  pushed: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final line = find.text('Manga · next: Chapter 2');
    await pumpUntil(tester, () => line.evaluate().isNotEmpty, what: 'the line');

    final remove = find.byTooltip('Remove').hitTestable();
    await tester.drag(find.text('Series'), const Offset(-380, 0));
    await _rest(tester);
    expect(line, findsOneWidget);
    expect(remove, findsOneWidget);
    await tester.tapAt(const Offset(200, 600));
    await _rest(tester);
    expect(remove, findsNothing);

    await tester.drag(find.text('Series'), const Offset(-120, 0));
    await _rest(tester);
    await tester.tap(remove);
    final undo = find.text('Undo');
    await pumpUntil(tester, () => undo.evaluate().isNotEmpty, what: 'Undo');
    expect(line, findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(undo);
    await pumpUntil(tester, () => line.evaluate().isNotEmpty, what: 'Undo');
    expect(db.historys.countSync(), 1);

    ProviderScope.containerOf(tester.element(find.byType(ActivityScreen)))
        .read(hideItemsStateProvider.notifier)
        .set(['/MangaLibrary']);
    await pumpUntil(tester, () => line.evaluate().isEmpty, what: 'its kind');
    expect(find.widgetWithText(ChoiceChip, 'Manga'), findsNothing);

    ProviderScope.containerOf(tester.element(find.byType(ActivityScreen)))
        .read(currentKindProvider.notifier)
        .set(ItemType.manga);
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Upcoming'));
    await tester.pump();
    await tester.tap(find.text('Upcoming'));
    await pumpUntil(
      tester,
      () => find.text('Nothing expected yet').evaluate().isNotEmpty,
      what: 'Upcoming',
    );
    await tester.pump(const Duration(seconds: 1));
    await unmountAndClose(tester, db);
  });

  testWidgets('a finished line leads on once a new chapter came', (
    tester,
  ) async {
    final manga = testManga(id: 1, name: 'Series');
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 1, unread: 2);
      _read(db, manga, 1, 0);
    });
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          const Scaffold(
            body: HistoryTab(kinds: [ItemType.manga], query: ''),
          ),
        ),
      ),
    );
    await pumpUntil(
      tester,
      () => find.textContaining('Chapter 1').evaluate().isNotEmpty,
      what: 'the line',
    );
    db.writeTxnSync(() {
      _chapters(db, manga, 2, 2, unread: 2);
      db.mangas.putSync(manga..lastUpdate = 1);
    });
    await pumpUntil(
      tester,
      () => find.text('next: Chapter 2').evaluate().isNotEmpty,
      what: 'the new chapter',
    );
    await unmountAndClose(tester, db);
  });

  testWidgets('marking a held finished line marks the chapter it names', (
    tester,
  ) async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 2, unread: 2);
      _read(db, manga, 1, 0);
    });
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          navigatorKey: navigatorKey,
          const Scaffold(
            body: HistoryTab(kinds: [ItemType.manga], query: ''),
          ),
        ),
      ),
    );
    final line = find.text('Series');
    await pumpUntil(tester, () => line.evaluate().isNotEmpty);
    await tester.longPress(line);
    await tester.pumpAndSettle();
    final tab = tester.state(find.byType(HistoryTab)) as ActivitySelection;
    tab
        .selectionActions(tester.element(find.byType(HistoryTab)))
        .firstWhere((action) => action.id == 'read')
        .onPressed!();
    await pumpUntil(
      tester,
      () => !(db.chapters.getSync(1001)!.isRead ?? false),
      what: 'chapter 1 unread',
    );
    expect(db.chapters.getSync(1002)!.isRead, isFalse);
    await tester.pump(const Duration(seconds: 12));
    await unmountAndClose(tester, db);
  });

  testWidgets('Undo brings back every line removed one after the other', (
    tester,
  ) async {
    db.writeTxnSync(() {
      for (var i = 1; i <= 3; i++) {
        final manga = testManga(id: i, name: 'Series $i');
        db.mangas.putSync(manga);
        _chapters(db, manga, 1, 1);
        _read(db, manga, 1, i);
      }
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          navigatorKey: navigatorKey,
          const Scaffold(
            body: HistoryTab(kinds: [ItemType.manga], query: ''),
          ),
        ),
      ),
    );
    Finder line(int i) => find.text('Series $i');
    Future<void> remove(int i) async {
      await tester.drag(line(i), const Offset(-120, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove').hitTestable());
      await tester.pumpAndSettle();
      expect(line(i), findsNothing);
    }

    await pumpUntil(tester, () => line(1).evaluate().isNotEmpty);
    await remove(1);
    await remove(2);
    expect(find.text('2 removed from History and Continue'), findsOneWidget);
    await tester.tap(find.text('Undo').hitTestable());
    await pumpUntil(tester, () => line(1).evaluate().isNotEmpty);
    expect(line(2), findsOneWidget);
    int lines() => historyRepository.mangaIdsByItemType(ItemType.manga).length;
    expect(lines(), 3);

    await remove(3);
    await tester.pumpWidget(const SizedBox());
    await pumpUntil(tester, () => lines() == 2);
    await unmountAndClose(tester, db);
  });

  testWidgets('a line removed for good is back once its title is read again', (
    tester,
  ) async {
    final manga = testManga(name: 'Series');
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 1);
      _read(db, manga, 1, 1);
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          navigatorKey: navigatorKey,
          const Scaffold(
            body: HistoryTab(kinds: [ItemType.manga], query: ''),
          ),
        ),
      ),
    );
    final line = find.text('Series');
    int lines() => historyRepository.mangaIdsByItemType(ItemType.manga).length;

    await pumpUntil(tester, () => line.evaluate().isNotEmpty);
    await tester.drag(line, const Offset(-120, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove').hitTestable());
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 12));
    await pumpUntil(tester, () => lines() == 0, what: 'the line gone');
    expect(line, findsNothing);

    await whilePumping(
      tester,
      () => historyRepository.readNow(manga, db.chapters.getSync(1001)!),
    );
    await pumpUntil(tester, () => line.evaluate().isNotEmpty, what: 'the line');
    await unmountAndClose(tester, db);
  });

  testWidgets('a list out of sight keeps its place', (tester) async {
    db.writeTxnSync(() {
      for (var i = 1; i <= 40; i++) {
        final manga = testManga(id: i, name: 'Series $i');
        db.mangas.putSync(manga);
        _chapters(db, manga, 1, 1);
        _read(db, manga, 1, i);
      }
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        child: testRouterApp(
          GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => const ActivityScreen(
                  part: ActivityPart.history,
                  pushed: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final first = find.text('Series 1');
    await pumpUntil(tester, () => first.evaluate().isNotEmpty, what: 'lines');
    await tester.drag(first, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(first, findsNothing);

    await tester.ensureVisible(find.text('Upcoming'));
    await tester.pump();
    await tester.tap(find.text('Upcoming'));
    await tester.pump(const Duration(seconds: 1));
    final page = tester.element(find.byType(ActivityScreen));
    final clock = PrimaryScrollController.of(page);
    if (clock.hasClients) clock.jumpTo(0);
    await tester.ensureVisible(find.text('History'));
    await tester.pump();
    await tester.tap(find.text('History'));
    await tester.pump(const Duration(seconds: 1));
    expect(first, findsNothing);
    await unmountAndClose(tester, db);
  });

  testWidgets('back from another tab, Updates has nothing new', (tester) async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 1);
      db.updates.putSync(
        Update(mangaId: 1, chapterName: 'Chapter 1', date: '$_now')
          ..chapter.value = db.chapters.getSync(1001),
      );
    });
    final shown = ValueNotifier(true);
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerCurrentLocationStateProvider.overrideWith(_Location.new),
        ],
        child: testApp(
          ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, enabled, child) =>
                TickerMode(enabled: enabled, child: child!),
            child: const ActivityScreen(part: ActivityPart.updates),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ActivityScreen)),
    );
    final location = container.read(
      routerCurrentLocationStateProvider.notifier,
    ) as _Location;
    final news = find.text('NEW');
    location.go('/updates');
    await pumpUntil(tester, () => news.evaluate().isNotEmpty, what: 'New');
    shown.value = false;
    await tester.pump();
    location.go('/MangaLibrary');
    await _rest(tester);
    shown.value = true;
    location.go('/updates');
    await _rest(tester);
    expect(find.text('Series'), findsOneWidget);
    expect(news, findsNothing);

    container.read(activityKindProvider.notifier).show(ItemType.anime);
    container.read(hideItemsStateProvider.notifier).set(['/AnimeLibrary']);
    await _rest(tester);
    await tester.tap(find.byIcon(Symbols.more_vert_rounded));
    await _rest(tester);
    await tester.tap(find.text('Remove everything'));
    await _rest(tester);
    expect(
      find.textContaining('Remove everything from Updates?'),
      findsOneWidget,
    );
    await unmountAndClose(tester, db);
  });

  testWidgets('a list out of sight works nothing out', (tester) async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 4, unread: 2);
      _read(db, manga, 1, 0);
      db.updates.putSync(
        Update(mangaId: 1, chapterName: 'Chapter 4', date: '$_now')
          ..chapter.value = db.chapters.getSync(1004),
      );
    });
    final seen = ValueNotifier(true);
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: ValueListenableBuilder(
              valueListenable: seen,
              builder: (context, enabled, child) =>
                  TickerMode(enabled: enabled, child: child!),
              child: UpdateTab(
                kinds: const [ItemType.manga],
                query: '',
                onRefresh: () {},
              ),
            ),
          ),
        ),
      ),
    );
    Finder next(int n) => find.text('Chapter 4 · next: Chapter $n');
    await pumpUntil(tester, () => next(2).evaluate().isNotEmpty, what: 'row');

    seen.value = false;
    await tester.pump();
    await tester.runAsync(() async {
      db.writeTxnSync(
        () => db.chapters.putSync(db.chapters.getSync(1002)!..isRead = true),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump();
    expect(next(2), findsOneWidget);
    seen.value = true;
    await pumpUntil(tester, () => next(3).evaluate().isNotEmpty, what: 'next');
    await unmountAndClose(tester, db);
  });

  testWidgets('with Downloaded only on, a line goes on with what is downloaded '
      'as soon as it is, and Download with the chapter after', (tester) async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 4, unread: 2);
      _read(db, manga, 1, 0);
      db.updates.putSync(
        Update(mangaId: 1, chapterName: 'Chapter 4', date: '$_now')
          ..chapter.value = db.chapters.getSync(1004),
      );
      db.settings.putSync(Settings()..downloadedOnlyMode = true);
      db.sources.putSync(
        Source(name: 'Demo', lang: 'en', isAdded: true, isActive: true),
      );
    });
    void downloaded(int n) => db.writeTxnSync(
      () => db.downloads.putSync(
        Download(
          id: 1000 + n,
          succeeded: 1,
          failed: 0,
          total: 1,
          isDownload: true,
          isStartDownload: false,
        ),
      ),
    );
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadChapterProvider.overrideWith((ref, argument) async {}),
          processDownloadsProvider.overrideWith((ref) async {}),
        ],
        child: testApp(
          navigatorKey: navigatorKey,
          Scaffold(
            body: Column(
              children: [
                const Expanded(
                  child: HistoryTab(kinds: [ItemType.manga], query: ''),
                ),
                Expanded(
                  child: UpdateTab(
                    kinds: const [ItemType.manga],
                    query: '',
                    onRefresh: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    ProviderScope.containerOf(tester.element(find.byType(HistoryTab)))
        .listen(installedSourcesProvider, (_, _) {});
    Future<void> both(String history, String updates) => pumpUntil(
      tester,
      () =>
          find.textContaining(history).evaluate().isNotEmpty &&
          find.textContaining(updates).evaluate().isNotEmpty,
      what: '$history and $updates',
    );
    await both('Chapter 1 · read', 'Chapter 4');
    downloaded(3);
    await both('next: Chapter 3', 'Chapter 4 · next: Chapter 3');
    downloaded(2);
    await both('next: Chapter 2', 'Chapter 4 · next: Chapter 2');

    await whilePumping(tester, () => db.writeTxn(() => db.downloads.clear()));
    await both('Chapter 1 · read', 'Chapter 4');
    await tester.longPress(find.text('Series').first);
    await tester.pumpAndSettle();
    final tab = tester.state(find.byType(HistoryTab)) as ActivitySelection;
    tab
        .selectionActions(tester.element(find.byType(HistoryTab)))
        .firstWhere((action) => action.id == 'download')
        .onPressed!();
    await pumpUntil(
      tester,
      () => db.downloads.countSync() > 0,
      what: 'a download',
    );
    expect(db.downloads.where().findAllSync().single.id, 1002);
    await tester.pump(const Duration(seconds: 12));
    await unmountAndClose(tester, db);
  });

  testWidgets('a selection ends as a link leads away', (tester) async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 1);
      _read(db, manga, 1, 0);
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routerCurrentLocationStateProvider.overrideWith(_Location.new),
        ],
        child: testApp(const ActivityScreen(part: ActivityPart.history)),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text('Series').evaluate().isNotEmpty,
      what: 'the line',
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ActivityScreen)),
    );
    container.listen(isLongPressedStateProvider, (_, _) {});
    await tester.longPress(find.text('Series'));
    await tester.pump();
    expect(container.read(isLongPressedStateProvider), isTrue);

    (container.read(routerCurrentLocationStateProvider.notifier) as _Location)
        .go('/MangaLibrary');
    await tester.pump();
    expect(container.read(isLongPressedStateProvider), isFalse);
    await unmountAndClose(tester, db);
  });

  testWidgets('history pulled down syncs', (tester) async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 1);
      _read(db, manga, 1, 0);
      db.syncPreferences.putSync(
        SyncPreference(
          syncId: 1,
          syncOn: true,
          server: SyncPreference.thisDeviceHost,
        ),
      );
    });
    final server = _Server();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [syncServerProvider(syncId: 1).overrideWith(() => server)],
        child: testApp(
          const Scaffold(
            body: HistoryTab(kinds: [ItemType.manga], query: ''),
          ),
        ),
      ),
    );
    await tester.fling(find.text('Series'), const Offset(0, 300), 1000);
    await pumpUntil(tester, () => server.syncs > 0, what: 'a sync');
    await _rest(tester);
    expect(server.syncs, 1);
    await unmountAndClose(tester, db);
  });

  testWidgets('failures under one kind open and retry as that kind', (
    tester,
  ) async {
    db.writeTxnSync(() {
      db.settings.putSync(
        Settings()
          ..updateErrorsList = [
            UpdateError(mangaId: 1, name: 'Comic', error: 'HTTP 503'),
            UpdateError(mangaId: 2, name: 'Show', error: 'HTTP 503'),
          ],
      );
      db.mangas.putAllSync([
        testManga(id: 1, name: 'Comic'),
        testManga(id: 2, name: 'Show', itemType: ItemType.anime),
      ]);
    });
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: UpdatesLine(kinds: const [ItemType.anime], onCheck: () {}),
          ),
        ),
      ),
    );
    await tester.tap(find.text('1 failed'));
    await _rest(tester);
    expect(find.text('Show'), findsOneWidget);
    expect(find.text('Comic'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(ShioriMenuButton),
      ),
    );
    await _rest(tester);
    await tester.tap(find.text('Clear all'));
    await _rest(tester);
    expect(
      [for (final e in db.settings.getSync(227)!.updateErrorsList!) e.mangaId],
      [1],
    );
    await unmountAndClose(tester, db);
  });

  testWidgets('Check now looks at every kind, whatever the chip says', (
    tester,
  ) async {
    mockConnectivity(tester.binding.defaultBinaryMessenger);
    db.writeTxnSync(() {
      db.mangas.putAllSync([
        testManga(id: 1, name: 'Comic'),
        testManga(id: 2, name: 'Show', itemType: ItemType.anime),
      ]);
    });
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          const ActivityScreen(part: ActivityPart.updates, pushed: true),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ActivityScreen)),
    );
    container.read(activityKindProvider.notifier).show(ItemType.anime);
    await pumpUntil(
      tester,
      () => find.text('Check now').evaluate().isNotEmpty,
      what: 'the line',
    );
    List<int> checked() => db.settings.getSync(227)?.libraryCheckedAt ?? [];
    await tester.tap(find.text('Check now'));
    await pumpUntil(tester, () => checked().isNotEmpty, what: 'the check');
    expect([for (final at in checked()) at > 0], [true, true, true]);
    BotToast.cleanAll();
    await tester.pump(const Duration(seconds: 15));
    await unmountAndClose(tester, db);
  });

  testWidgets('an empty search under several kinds names the one it searches', (
    tester,
  ) async {
    useScreen(tester, const Size(400, 900));
    Widget lists(List<ItemType> kinds) => ProviderScope(
      child: testApp(
        Scaffold(
          body: Column(
            children: [
              Expanded(
                child: HistoryTab(kinds: kinds, query: 'zzz'),
              ),
              Expanded(
                child: UpdateTab(kinds: kinds, query: 'zzz', onRefresh: () {}),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpWidget(lists(const [ItemType.manga, ItemType.anime]));
    final named = find.text('Search all sources · Manga');
    await pumpUntil(tester, () => named.evaluate().length == 2, what: 'names');
    await tester.pumpWidget(lists(const [ItemType.manga]));
    final plain = find.text('Search all sources');
    await pumpUntil(tester, () => plain.evaluate().length == 2, what: 'one');
    await unmountAndClose(tester, db);
  });

  testWidgets('Download for a title whose source is gone says so', (
    tester,
  ) async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 1, unread: 1);
    });
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  downloadFromSources(context, [db.chapters.getSync(1001)!]),
              child: const Text('Go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await _rest(tester);
    expect(find.text("Demo isn't installed"), findsOneWidget);
    expect(db.downloads.countSync(), 0);
    BotToast.cleanAll();
    await tester.pump(const Duration(seconds: 15));
    await unmountAndClose(tester, db);
  });

  void update(int title, int chapter, int ago) => db.updates.putSync(
    Update(mangaId: title, chapterName: '$chapter', date: '${_now - ago}')
      ..chapter.value = db.chapters.getSync(title * 1000 + chapter),
  );

  Widget updates() => ProviderScope(
    child: testApp(
      Scaffold(
        body: UpdateTab(
          kinds: const [ItemType.manga],
          query: '',
          onRefresh: () {},
        ),
      ),
    ),
  );

  testWidgets('a title listed under two days is worked out once for each', (
    tester,
  ) async {
    db.writeTxnSync(() {
      db.settings.putSync(Settings()..updatesLastSeenAt = _now + 60000);
      for (final id in [1, 2]) {
        final manga = testManga(id: id, name: 'Series $id');
        db.mangas.putSync(manga);
        _chapters(db, manga, 1, 2, unread: 1);
      }
      update(1, 2, 0);
      update(1, 1, 48 * 3600000);
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(updates());
    final rows = find.text('Series 1');
    await pumpUntil(tester, () => rows.evaluate().length == 2, what: 'days');
    final tab = tester.state<UpdateTabState>(find.byType(UpdateTab));
    final before = tab.lookups;
    db.writeTxnSync(() => update(2, 1, 1000));
    await pumpUntil(
      tester,
      () => find.text('Series 2').evaluate().isNotEmpty,
      what: 'the new row',
    );
    expect(tab.lookups, before + 1);
    await unmountAndClose(tester, db);
  });

  testWidgets('unfolded, New works out only the lines in sight', (
    tester,
  ) async {
    db.writeTxnSync(() {
      db.settings.putSync(Settings()..updatesLastSeenAt = 1);
      for (var id = 1; id <= 40; id++) {
        final manga = testManga(id: id, name: 'Series $id');
        db.mangas.putSync(manga);
        _chapters(db, manga, 1, 1);
        update(id, 1, id * 1000);
      }
    });
    useScreen(tester, const Size(400, 860));
    await tester.pumpWidget(updates());
    final more = find.byType(MoreTitles);
    await pumpUntil(tester, () => more.evaluate().isNotEmpty, what: 'New');
    await tester.tap(more);
    await _rest(tester);
    final tab = tester.state<UpdateTabState>(find.byType(UpdateTab));
    expect(tab.lookups, lessThan(25));
    await unmountAndClose(tester, db);
  });

  testWidgets('what was removed stays away from a list built anew', (
    tester,
  ) async {
    db.writeTxnSync(() {
      final manga = testManga(id: 1, name: 'Series');
      db.mangas.putSync(manga);
      _chapters(db, manga, 1, 1);
      update(1, 1, 0);
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(removedUpdatesProvider.notifier).add([
      db.updates.where().findFirstSync()!.id!,
    ]);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: testApp(
          Scaffold(
            body: UpdateTab(
              kinds: const [ItemType.manga],
              query: '',
              onRefresh: () {},
            ),
          ),
        ),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text('No recent updates').evaluate().isNotEmpty,
      what: 'an empty list',
    );
    expect(find.text('Series'), findsNothing);
    await unmountAndClose(tester, db);
  });
}

class _Location extends RouterCurrentLocationState {
  @override
  String? build() => '/history';

  void go(String location) => state = location;
}
