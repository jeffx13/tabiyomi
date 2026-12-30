// ignore_for_file: depend_on_referenced_packages

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:collection/collection.dart';
import 'package:go_router/go_router.dart';

import 'dart:async';

import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/generated/app_localizations_en.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/modules/more/categories/widgets/default_category_row.dart';
import 'package:mangayomi/modules/settings/player/custom_button_screen.dart';
import 'package:mangayomi/modules/settings/setting_segments.dart';
import 'package:mangayomi/modules/settings/settings_index.dart';
import 'package:mangayomi/modules/settings/settings_pages.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/providers/learning_provider.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart' as app;
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shiori/shiori.dart';

import '../../support/pump_until.dart';
import '../../support/shots.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';

class _Options extends BookReaderOptionsNotifier {
  @override
  BookReaderOptions build() => BookReaderOptions();
}

void main() {
  final en = AppLocalizationsEn();

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = useTestFolders();
    PackageInfo.setMockInitialValues(
      appName: 'app',
      packageName: 'app',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    await loadIsar();
    app.isar = await StorageProvider().initDB(dir.path);
    app.isar.writeTxnSync(
      () => app.isar.categorys.putSync(
        Category(name: 'Later', forItemType: ItemType.manga),
      ),
    );
    app.isar.writeTxnSync(
      () => app.isar.settings.putSync(
        Settings()
          ..followSystemTheme = false
          ..autoLibraryUpdateInterval = 24
          ..deleteDownloadAfterReading = true
          ..downloadNewChapters = true
          ..allowConcurrentDownloads = true
          ..checkForExtensionUpdates = true
          ..doHEnabled = true
          ..appLockEnabled = true
          ..volumeKeysPaging = true
          ..splitWidePages = true
          ..dualPageRotateToFit = true
          ..landscapeZoom = true
          ..flashOnPageChange = true
          ..enableDiscordRpc = true,
      ),
    );
  });
  // Don't close the db, it hangs on watchers opened on a fake clock
  tearDown(() => debugPlatformOverride = null);

  final rows = <SettingsEntry, String?>{};

  final tabs = <SettingsEntry, SettingsTab?>{};

  Future<void> round(WidgetTester tester) async {
    await aMoment(tester);
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    required bool Function() shows,
    Size size = const Size(600, 6000),
  }) async {
    useScreen(tester, size);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bookReaderOptionsProvider.overrideWith(_Options.new),
          deviceReadsPicturesProvider.overrideWith((ref) => true),
        ],
        child: shotApp(
          Consumer(
            builder: (context, ref, _) {
              rows.clear();
              for (final entry in settingsEntries()) {
                final unmet = entry.needs
                    .where((n) => !n.met(ref, context))
                    .firstOrNull;
                rows[entry] = unmet?.row(en);
                tabs[entry] = unmet?.tab ?? entry.tab;
              }
              return page;
            },
          ),
        ),
      ),
    );
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    do {
      await round(tester);
    } while (!shows() && DateTime.now().isBefore(deadline));
  }

  /// A read cut off by the test end never gives its thread back
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 40; i++) {
      await round(tester);
    }
  }

  Set<String> texts(WidgetTester tester) => {
    for (final text in tester.widgetList<Text>(find.byType(Text))) ?text.data,
  };

  List<String> missing(
    WidgetTester tester,
    SettingsPage page,
    SettingsTab? tab,
  ) {
    final shown = texts(tester);
    final groups = {
      ...shown,
      for (final label in tester.widgetList<ShioriGroupLabel>(
        find.byType(ShioriGroupLabel),
      ))
        label.title,
    };
    final wanted = <String>[];
    for (final entry in rows.keys.toList()) {
      if (entry.page != page || tabs[entry] != tab) continue;
      if (entry.route != null || entry.whole) continue;
      final title = rows[entry] ?? entry.opener?.call(en) ?? entry.title(en);
      if (entry.isGroup && rows[entry] == null) {
        if (!groups.contains(title)) wanted.add('group $title');
        continue;
      }
      if (!shown.contains(title) && !groups.contains(title)) wanted.add(title);
      if (entry.group?.call(en) case final group?
          when rows[entry] == null && !groups.contains(group)) {
        wanted.add('group $group over $title');
      }
    }
    return wanted;
  }

  String? outOfOrder(WidgetTester tester, SettingsPage page, SettingsTab? tab) {
    final places = <String, List<double>>{};
    for (final element in find.bySubtype<StatelessWidget>().evaluate()) {
      final title = switch (element.widget) {
        ShioriGroupLabel(:final title) => title,
        Text(:final data?) => data,
        _ => null,
      };
      if (title == null) continue;
      final box = element.renderObject! as RenderBox;
      (places[title] ??= []).add(box.localToGlobal(Offset.zero).dy);
    }
    var last = 0.0;
    for (final entry in rows.keys) {
      if (entry.page != page || entry.tab != tab) continue;
      if (entry.route != null || entry.whole || entry.opener != null) continue;
      if (rows[entry] != null) continue;
      final title = entry.title(en);
      final next = places[title]?.where((y) => y >= last).minOrNull;
      if (next == null) return title;
      last = next;
    }
    return null;
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.windows]) {
    for (final page in SettingsPage.values) {
      if (page == SettingsPage.keyboard) continue;
      testWidgets(
        '$platform: ${page.name} has the rows search names, in order',
        (tester) async {
          debugPlatformOverride = platform;
          for (final tab in page.tabs.isEmpty ? [null] : page.tabs) {
            await open(
              tester,
              SettingsPageView(
                page,
                key: ValueKey(tab),
                target: SettingsTarget(tab: tab),
              ),
              shows: () => missing(tester, page, tab).isEmpty,
            );
            final wanted = missing(tester, page, tab);
            expect(wanted, isEmpty, reason: '${tab?.name}');
            expect(
              outOfOrder(tester, page, tab),
              isNull,
              reason: '${tab?.name}',
            );
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
            rows.clear();
          }
          await close(tester);
        },
      );
    }
  }

  testWidgets('the sync tab has the rows search names, however it syncs', (
    tester,
  ) async {
    debugPlatformOverride = TargetPlatform.iOS;
    const page = SettingsPage.backup;
    const tab = SettingsTab.sync;
    addTearDown(
      () => app.isar.writeTxnSync(() => app.isar.syncPreferences.clearSync()),
    );
    for (final prefs in [
      SyncPreference(
        syncId: 1,
        server: 'https://10.0.0.2:53319',
        hostFingerprint: 'ab',
      ),
      for (final storage in [SyncPreference.webDav, SyncPreference.googleDrive])
        SyncPreference(
          syncId: 1,
          server: 'https://files.test',
          storage: storage,
        ),
    ]) {
      app.isar.writeTxnSync(() => app.isar.syncPreferences.putSync(prefs));
      await open(
        tester,
        SettingsPageView(page, target: const SettingsTarget(tab: tab)),
        shows: () => missing(tester, page, tab).isEmpty,
      );
      expect(missing(tester, page, tab), isEmpty, reason: '${prefs.storage}');
      await tester.pumpWidget(const SizedBox());
      rows.clear();
    }
    await close(tester);
  });

  testWidgets('a page lists its rows for the search, and goes to the one '
      'tapped', (tester) async {
    debugPlatformOverride = TargetPlatform.iOS;
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('the list')),
        for (final page in [SettingsPage.player, SettingsPage.library])
          GoRoute(
            path: page.route,
            builder: (context, state) => SettingsPageView(
              page,
              key: state.pageKey,
              target: state.extra as SettingsTarget?,
            ),
          ),
      ],
    );
    addTearDown(router.dispose);
    useScreen(tester, const Size(393, 852));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          theme: testTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    unawaited(router.push(SettingsPage.player.route));
    await tester.pumpAndSettle();
    Future<void> look(String text) async {
      await tester.tap(find.byTooltip(en.search_settings));
      await tester.pumpAndSettle();
      if (text.isNotEmpty) await tester.enterText(find.byType(TextField), text);
      await tester.pumpAndSettle();
    }

    await look('');
    expect(find.text(en.default_playback_speed_length), findsOneWidget);
    expect(find.text(en.auto_library_update), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await look('stream info');
    await tester.tap(find.text(en.stream_stats));
    await tester.pumpAndSettle();
    expect(find.text(en.stream_stats), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('the list'), findsOneWidget);

    unawaited(router.push(SettingsPage.player.route));
    await tester.pumpAndSettle();
    await look('automatic library');
    await tester.tap(find.text(en.auto_library_update));
    await tester.pumpAndSettle();
    expect(find.text(en.edit_categories), findsOneWidget);
    await close(tester);
  });

  testWidgets('default categories are offered in the person\'s order', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: DefaultCategoryRow(
            itemType: ItemType.manga,
            settings: Settings(),
            categories: [
              Category(id: 1, name: 'Made first', forItemType: ItemType.manga)
                ..pos = 1,
              Category(id: 2, name: 'Moved up', forItemType: ItemType.manga)
                ..pos = 0,
            ],
            title: 'Manga',
          ),
        ),
      ),
    );
    await tester.tap(find.text('Manga'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Moved up')).dy,
      lessThan(tester.getTopLeft(find.text('Made first')).dy),
    );
  });

  testWidgets('segments lay out in a menu, which measures its content', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: IntrinsicWidth(
            child: SettingSegments<int>(
              title: 'Outline',
              value: 0,
              values: const {0: 'None', 1: 'Thin'},
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Thin'), findsOneWidget);
  });

  testWidgets('leaving a changed custom button asks first', (tester) async {
    await open(
      tester,
      const CustomButtonScreen(),
      size: const Size(393, 852),
      shows: () => find.text('Add custom button').evaluate().isNotEmpty,
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('Add custom button'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), 'mp.command("x")');
    await tester.pump();

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('mp.command("x")'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.discard));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await close(tester);
  });

  testWidgets('the voice row asks for a language, then offers its voices', (
    tester,
  ) async {
    debugPlatformOverride = TargetPlatform.iOS;
    const tts = MethodChannel('flutter_tts');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      tts,
      (call) async => switch (call.method) {
        'getLanguages' => ['ja-JP', 'en-US', 'en-GB'],
        'getVoices' => <Object>[],
        _ => 1,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(tts, null));
    await open(
      tester,
      const SettingsPageView(
        SettingsPage.novelReader,
        target: SettingsTarget(tab: SettingsTab.readAloud),
      ),
      size: const Size(393, 852),
      shows: () => find.text(en.book_voice).evaluate().isNotEmpty,
    );
    await tester.tap(find.text(en.book_voice));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile).hitTestable(), findsWidgets);
    expect(find.textContaining('English'), findsOneWidget);
    expect(find.textContaining('日本語'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a result opens its tab, shows its row and flashes it', (
    tester,
  ) async {
    debugPlatformOverride = TargetPlatform.iOS;
    await open(
      tester,
      SettingsPageView(
        SettingsPage.mangaReader,
        target: SettingsTarget(
          tab: SettingsTab.pages,
          row: en.webtoon_side_padding,
        ),
      ),
      size: const Size(393, 700),
      shows: () => find.text(en.webtoon_side_padding).evaluate().isNotEmpty,
    );
    var flashed = false;
    final flash = find.byWidgetPredicate(
      (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_FlashPainter',
    );
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      flashed = flashed || flash.evaluate().isNotEmpty;
    }
    expect(find.text(en.webtoon_side_padding).hitTestable(), findsOneWidget);
    expect(flashed, isTrue);
    expect(flash, findsNothing);
    await close(tester);
  });
}
