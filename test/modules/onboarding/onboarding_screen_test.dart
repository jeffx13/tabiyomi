import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/browse_state_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/onboarding/onboarding_screen.dart';
import 'package:mangayomi/modules/settings/browse/repositories.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/local_books/local_folder_providers.dart';
import 'package:mangayomi/utils/platform_utils.dart';

import '../../support/test_app.dart';

const _goodUrl = 'https://example.invalid/index.json';
const _deadUrl = 'https://example.invalid/gone.json';
const _slowUrl = 'https://example.invalid/slow.json';
late Completer<RepoInfo?> _slow;

List<Override> _overrides([Locale? device]) => [
  for (final type in ItemType.values)
    extensionsRepoStateProvider(type).overrideWith(() => _StubRepoState()),
  getRepoInfosProvider(jsonUrl: _goodUrl).overrideWith(
    (ref) async => (
      repo: Repo(name: 'Test repo', jsonUrl: _goodUrl),
      kinds: {ItemType.manga, ItemType.anime},
      runsHere: true,
    ),
  ),
  getRepoInfosProvider(jsonUrl: _deadUrl)
      .overrideWith((ref) async => throw const SocketException('no such host')),
  getRepoInfosProvider(jsonUrl: _slowUrl).overrideWith((_) => _slow.future),
  for (final type in ItemType.values)
    repoSourceCountsProvider(type).overrideWith((_) => Stream.value(const {})),
  localFoldersStateProvider.overrideWith(_StubLocalFolders.new),
  hideItemsStateProvider.overrideWith(_StubHideItems.new),
  l10nLocaleStateProvider.overrideWith(() => _StubLocale(device)),
];

void main() {
  tearDown(() => debugIsTvOverride = null);

  Future<void> pump(
    WidgetTester tester, {
    Brightness? brightness,
    bool disableAnimations = false,
    double textScale = 1,
    Size size = const Size(400, 2400),
    Locale? device,
  }) async {
    useScreen(tester, size);
    _slow = Completer();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: _overrides(device),
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: testTheme(brightness: brightness ?? Brightness.dark),
          // main.dart mounts it in builder, with no Navigator or Overlay above
          home: const SizedBox.shrink(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: disableAnimations,
              textScaler: TextScaler.linear(textScale),
            ),
            child: const OnboardingScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final field = find.byType(TextField);
  final add = find.widgetWithText(ShioriButton, 'Add');

  Future<void> type(WidgetTester tester, String address) async {
    await tester.enterText(field, address);
    await tester.pump();
  }

  Future<void> addRepo(WidgetTester tester, String address) async {
    await type(tester, address);
    await tester.tap(add);
    await tester.pumpAndSettle();
  }

  Future<void> toRepoStep(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(ShioriButton, 'Next'));
    await tester.pumpAndSettle();
  }

  group('system back', () {
    Future<void> pumpRouted(WidgetTester tester) async {
      useScreen(tester, const Size(400, 2400));
      await tester.pumpWidget(
        ProviderScope(
          overrides: _overrides(),
          child: MaterialApp.router(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: GoRouter(
              routes: [
                GoRoute(path: '/', builder: (_, _) => const SizedBox.shrink()),
              ],
            ),
            builder: (context, child) => const OnboardingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> systemBack(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    testWidgets('goes back a step instead of popping the router underneath', (
      tester,
    ) async {
      await pumpRouted(tester);
      await toRepoStep(tester);
      expect(find.text('Add a source'), findsOneWidget);

      await systemBack(tester);
      expect(find.text('Welcome to Tabiyomi'), findsOneWidget);
    });

    testWidgets('does nothing on the first step', (tester) async {
      await pumpRouted(tester);
      await systemBack(tester);
      expect(find.text('Welcome to Tabiyomi'), findsOneWidget);
    });
  });

  testWidgets('offers a way out without adding anything', (tester) async {
    await pump(tester);
    expect(find.widgetWithText(ShioriButton, 'Skip for now'), findsOneWidget);
  });

  group('the language', () {
    testWidgets("is the device's, on a button that opens all of them", (
      tester,
    ) async {
      await pump(tester, device: const Locale('tr'));
      await tester.tap(find.widgetWithText(ShioriButton, 'Türkçe'));
      await tester.pumpAndSettle();
      expect(find.text('Deutsch'), findsOneWidget);

      await tester.enterText(field, 'fran');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Français'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ShioriButton, 'Français'), findsOneWidget);
    });
  });

  testWidgets('sideways, the way on stands beside the words, on the screen', (
    tester,
  ) async {
    await pump(tester, size: const Size(852, 393));
    final next = tester.getRect(find.widgetWithText(ShioriButton, 'Next'));
    expect(next.bottom, lessThan(393));
    expect(
      next.left,
      greaterThan(tester.getRect(find.text('Welcome to Tabiyomi')).right),
    );
  });

  group('the steps', () {
    testWidgets('opens by asking which libraries the user reads', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Welcome to Tabiyomi'), findsOneWidget);
      for (final label in ['Manga', 'Anime', 'Novel']) {
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('asks for a source right after the libraries', (tester) async {
      await pump(tester);
      await toRepoStep(tester);
      expect(find.text('Add a source'), findsOneWidget);
      expect(field, findsOneWidget);
    });

    testWidgets('keeps at least one library selected', (tester) async {
      await pump(tester);
      final picked = find.byIcon(Symbols.check_circle_rounded);
      expect(picked, findsNWidgets(3));
      for (final label in ['Manga', 'Anime', 'Novel']) {
        await tester.tap(find.text(label));
        await tester.pump();
      }
      expect(picked, findsOneWidget);
    });
  });

  group('an address', () {
    testWidgets('is added to every library it has sources for', (tester) async {
      _StubRepoState.saved.clear();
      await pump(tester);
      await toRepoStep(tester);
      await addRepo(tester, _goodUrl);

      expect(_StubRepoState.saved.keys, [ItemType.manga, ItemType.anime]);
      expect(find.text('Test repo'), findsOneWidget);
      expect(find.widgetWithText(ShioriButton, 'Continue'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    });

    testWidgets('needs no https:// before it, and is taken once', (
      tester,
    ) async {
      await pump(tester);
      await toRepoStep(tester);
      await type(tester, 'example');
      expect(add, findsNothing);
      await addRepo(tester, _goodUrl.replaceFirst('https://', ''));
      expect(find.text('Test repo'), findsOneWidget);

      await type(tester, _goodUrl);
      expect(find.text('This repository is already added'), findsOneWidget);
      expect(add, findsNothing);
    });

    testWidgets('that a link adds meanwhile is shown', (tester) async {
      await pump(tester);
      await toRepoStep(tester);
      await ProviderScope.containerOf(tester.element(field))
          .read(extensionsRepoStateProvider(ItemType.novel).notifier)
          .set([Repo(name: 'Linked repo', jsonUrl: _goodUrl)]);
      await tester.pumpAndSettle();

      expect(find.text('Linked repo'), findsOneWidget);
      expect(find.widgetWithText(ShioriButton, 'Continue'), findsOneWidget);
    });

    testWidgets('that fails stays, and says what to do', (tester) async {
      await pump(tester);
      await toRepoStep(tester);
      await addRepo(tester, _deadUrl);
      expect(find.textContaining('Exception'), findsNothing);
      final advice = find.text(
        "Couldn't reach the repository. Check your connection.",
      );
      expect(advice, findsOneWidget);
      expect(add, findsOneWidget);

      await type(tester, _goodUrl);
      expect(advice, findsNothing);
    });

    testWidgets('half typed stays while another step is looked at', (
      tester,
    ) async {
      await pump(tester);
      await toRepoStep(tester);
      await type(tester, 'example.org/half');
      await tester.tap(find.byTooltip('Go back'));
      await tester.pumpAndSettle();
      await toRepoStep(tester);
      expect(find.text('example.org/half'), findsOneWidget);
    });

    testWidgets('is added while another step is looked at', (tester) async {
      await pump(tester);
      await toRepoStep(tester);
      await type(tester, _slowUrl);
      await tester.tap(add);
      await tester.pump();
      await tester.tap(find.byTooltip('Go back'));
      await tester.pumpAndSettle();
      _slow.complete((
        repo: Repo(name: 'Slow repo', jsonUrl: _slowUrl),
        kinds: {ItemType.manga},
        runsHere: true,
      ));
      await tester.pumpAndSettle();
      await toRepoStep(tester);
      expect(find.text('Slow repo'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    });
  });

  group('files you already have', () {
    testWidgets('are offered beside the repository, not under it', (
      tester,
    ) async {
      await pump(tester);
      await toRepoStep(tester);
      expect(
        find.widgetWithText(ShioriSettingRow, 'Open files'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(ShioriSettingRow, 'Add a folder'),
        findsOneWidget,
      );
    });

    testWidgets('are not offered before the source step', (tester) async {
      await pump(tester);
      expect(
        find.widgetWithText(ShioriSettingRow, 'Add a folder'),
        findsNothing,
      );
    });
  });

  group('restoring instead', () {
    testWidgets('is offered before the walk and where sources are added', (
      tester,
    ) async {
      await pump(tester);
      expect(
        find.widgetWithText(ShioriSettingRow, 'Restore a backup'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(ShioriButton, 'Next'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(ShioriSettingRow, 'Restore a backup'),
        findsOneWidget,
      );
    });
  });

  group('motion', () {
    Future<void> next(WidgetTester tester, {required bool still}) async {
      await pump(tester, disableAnimations: still);
      await tester.tap(find.widgetWithText(ShioriButton, 'Next'));
      await tester.pump();
    }

    testWidgets('a step change is animated', (tester) async {
      await next(tester, still: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Welcome to Tabiyomi'), findsOneWidget);
      expect(find.text('Add a source'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Tabiyomi'), findsNothing);
    });

    testWidgets('and is not when the platform asks for stillness', (
      tester,
    ) async {
      await next(tester, still: true);
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text('Welcome to Tabiyomi'), findsNothing);
      expect(find.text('Add a source'), findsOneWidget);
    });
  });

  group('floating widgets', () {
    testWidgets('the back arrow can show its tooltip', (tester) async {
      await pump(tester);
      await tester.tap(find.widgetWithText(ShioriButton, 'Next'));
      await tester.pumpAndSettle();
      final back = find.byTooltip('Go back');
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: tester.getCenter(back));
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveTo(tester.getCenter(back));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    });
  });

  group('going back', () {
    testWidgets('the first step has nothing to go back to', (tester) async {
      await pump(tester);
      expect(find.byTooltip('Go back'), findsNothing);
    });

    testWidgets('leads back to the step before', (tester) async {
      await pump(tester);
      await tester.tap(find.widgetWithText(ShioriButton, 'Next'));
      await tester.pumpAndSettle();
      expect(find.text('Add a source'), findsOneWidget);

      await tester.tap(find.byTooltip('Go back'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Tabiyomi'), findsOneWidget);
    });

    testWidgets('closes an open dialog before it leaves a step', (
      tester,
    ) async {
      await pump(tester);
      await toRepoStep(tester);
      showDialog<void>(
        context: tester.element(find.text('Add a source')),
        builder: (_) => const Dialog(child: Text('Asked')),
      );
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Asked'), findsNothing);
      expect(find.text('Add a source'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Add a source'), findsNothing);
    });
  });

  group('the step indicator', () {
    Iterable<double> dotWidths(WidgetTester tester) => tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .map((c) => (c.constraints?.maxWidth) ?? 0);

    testWidgets('marks the step you are on, and moves with you', (
      tester,
    ) async {
      await pump(tester);
      expect(dotWidths(tester).first, greaterThan(dotWidths(tester).last));

      await tester.tap(find.widgetWithText(ShioriButton, 'Next'));
      await tester.pumpAndSettle();
      final widths = dotWidths(tester).toList();
      expect(widths[1], greaterThan(widths[0]));
    });
  });

  group('large text', () {
    testWidgets('the first step still fits at double size', (tester) async {
      await pump(tester, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(ShioriButton, 'Next'), findsOneWidget);
    });

    testWidgets('and so does the source step, which carries the most', (
      tester,
    ) async {
      await pump(tester, textScale: 2);
      await toRepoStep(tester);
      expect(tester.takeException(), isNull);
      expect(field, findsOneWidget);
    });
  });

  group('the app mark', () {
    Image logo(WidgetTester tester) =>
        tester.widget<Image>(find.byType(Image).first);

    String asset(WidgetTester tester) =>
        (logo(tester).image as AssetImage).assetName;

    testWidgets('is the silhouette, tinted white, on a dark theme', (
      tester,
    ) async {
      await pump(tester, brightness: Brightness.dark);
      expect(asset(tester), 'assets/app_icons/mark.png');
      expect(logo(tester).color, Colors.white);
    });

    testWidgets('is the same silhouette, tinted black, on a light theme', (
      tester,
    ) async {
      await pump(tester, brightness: Brightness.light);
      expect(asset(tester), 'assets/app_icons/mark.png');
      expect(logo(tester).color, Colors.black);
    });
  });

  group('on a TV', () {
    final repoRow = find.widgetWithText(ShioriSettingRow, 'Add repository');

    setUp(() {
      debugIsTvOverride = true;
      _StubHideItems.lastSet = null;
    });

    testWidgets('asks for the language, and shows the one in use', (
      tester,
    ) async {
      await pump(tester, device: const Locale('tr'));
      expect(find.text('Choose your language'), findsOneWidget);
      final list = tester.getRect(
        find
            .ancestor(
              of: find.text('Türkçe'),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      final chosen = tester.getRect(find.text('Türkçe'));
      expect(chosen.top, greaterThan(list.top));
      expect(chosen.bottom, lessThan(list.bottom));

      await tester.ensureVisible(find.text('Deutsch'));
      await tester.tap(find.text('Deutsch'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Deutsch'),
          matching: find.byIcon(Symbols.check_rounded),
        ),
        findsOneWidget,
      );
    });

    testWidgets('never asks which libraries, it is a television', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Manga'), findsNothing);
      await toRepoStep(tester);
      expect(repoRow, findsOneWidget);
    });

    testWidgets('and hides the libraries it did not choose', (tester) async {
      await pump(tester);
      await tester.pumpAndSettle();

      final hidden = _StubHideItems.lastSet;
      expect(hidden, isNotNull, reason: 'the choice was written at all');
      expect(hidden, contains('/MangaLibrary'));
      expect(hidden, contains('/NovelLibrary'));
      expect(hidden, isNot(contains('/AnimeLibrary')));
    });

    testWidgets('files the repository under anime, the library it reads', (
      tester,
    ) async {
      _StubRepoState.saved.clear();
      await pump(tester);
      await toRepoStep(tester);
      await tester.tap(repoRow);
      await tester.pumpAndSettle();
      await addRepo(tester, _goodUrl);

      expect(field, findsNothing);
      expect(find.text('Test repo'), findsOneWidget);
      expect(_StubRepoState.saved[ItemType.anime]!.single.jsonUrl, _goodUrl);
    });

    testWidgets('the first row has the focus, so OK asks for the address', (
      tester,
    ) async {
      await pump(tester);
      await toRepoStep(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
    });

    testWidgets('says the repository can be added later instead', (
      tester,
    ) async {
      await pump(tester);
      await toRepoStep(tester);
      expect(
        find.text('You can add one later in Settings, under Sources.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(ShioriButton, 'Skip for now'), findsOneWidget);
    });

    testWidgets('but not where typing is easy', (tester) async {
      debugIsTvOverride = false;
      await pump(tester);
      await toRepoStep(tester);
      expect(
        find.text('You can add one later in Settings, under Sources.'),
        findsNothing,
      );
    });
  });
}

class _StubRepoState extends ExtensionsRepoState {
  static final saved = <ItemType, List<Repo>>{};

  @override
  List<Repo> build(ItemType itemType) => const [];

  @override
  Future<void> set(
    List<Repo> value, {
    bool refresh = true,
    bool found = false,
  }) async {
    saved[itemType] = value;
    state = value;
  }
}

class _StubLocalFolders extends LocalFoldersState {
  @override
  List<LocalFolder> build() => const [];

  @override
  void set(List<LocalFolder> value, {String? removing}) => state = value;
}

class _StubHideItems extends HideItemsState {
  /// Static because the autoDispose provider is rebuilt when read
  static List<String>? lastSet;

  @override
  List<String> build() => const [];

  @override
  void set(List<String> values) {
    lastSet = values;
    state = values;
  }
}

class _StubLocale extends L10nLocaleState {
  _StubLocale(this.device);
  final Locale? device;

  @override
  Locale build() => const Locale('en');

  @override
  void setLocale(Locale locale) => state = locale;

  @override
  void adoptDeviceLocaleIfUnset() {
    if (device case final locale?) state = locale;
  }
}
