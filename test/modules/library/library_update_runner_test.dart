import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/library/widgets/library_update_runner.dart';
import 'package:mangayomi/services/get_detail.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/library_updater.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/update_errors_provider.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/platform.dart';
import '../../support/pump_until.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/titles.dart';

void main() {
  late Isar db;
  var links = ['wifi'];
  final asked = <String>[];

  String? check;

  Future<MManga> Function(String url)? answer;

  setUp(() async {
    check = null;
    answer = null;
    db = await openTestDb();
    links = ['wifi'];
    asked.clear();
    db.writeTxnSync(
      () => db.sources.putAllSync([
        for (final kind in ItemType.values)
          Source(
            id: kind.index + 1,
            name: 'A',
            lang: 'en',
            itemType: kind,
            isAdded: true,
          ),
      ]),
    );
  });

  Future<void> open(
    WidgetTester tester,
    List<String> sources, {
    ItemType kind = ItemType.manga,
    List<ItemType>? kinds,
  }) async {
    useScreen(tester, const Size(400, 860));
    const channel = MethodChannel('dev.fluttercommunity.plus/connectivity');
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (_) async => links);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final titles = [
      for (final (i, source) in sources.indexed)
        testManga(
          id: i + 1,
          name: 'Title ${i + 1}',
          source: source,
          itemType: kinds?[i] ?? kind,
        )..lastUpdate = kinds == null ? null : 1,
    ];
    db.writeTxnSync(() {
      db.mangas.putAllSync(titles);
      for (final title in kinds == null ? const <Manga>[] : titles) {
        db.chapters.putSync(
          Chapter(mangaId: title.id, name: 'Chapter 1', url: '/1')
            ..manga.value = title,
        );
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          getDetailProvider.overrideWith((ref, args) {
            asked.add(args.url);
            if (check case final check?) {
              siteChecks.met(check);
              throw SourceFailure(
                'HTTP 403',
                SourceProblem.browserCheck,
                check: check,
              );
            }
            return answer?.call(args.url) ?? Completer<MManga>().future;
          }),
        ],
        child: testApp(
          navigatorKey: navigatorKey,
          Scaffold(
            body: Center(
              child: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => updateLibrary(
                    ref: ref,
                    context: context,
                    mangaList: titles,
                    itemType: kind,
                    wholeLibrary: true,
                  ),
                  child: const Text('Update'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Update'));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('Stop ends an update at once', (tester) async {
    await open(tester, ['A', 'A']);
    await pumpUntil(tester, () => asked.isNotEmpty);
    await settle(tester);
    expect(find.text('0 of 2'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await settle(tester);
    expect(find.text('Updating the library'), findsNothing);
    expect(find.textContaining('No new chapters'), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.text('Update')),
    );
    expect(container.read(libraryUpdateProvider), isFalse);
    await unmountAndClose(tester, db);
  });

  for (final (kind, said) in [
    (ItemType.manga, 'No new chapters'),
    (ItemType.anime, 'No new episodes'),
  ]) {
    testWidgets('an update of ${kind.name} says "$said"', (tester) async {
      answer = (url) async => MManga(name: 'Title', link: url);
      await open(tester, ['A'], kind: kind);
      await pumpUntil(tester, () => find.text(said).evaluate().isNotEmpty);
      await settle(tester);
      expect(
        db.settings.getSync(227)!.libraryCheckedAt!.map((at) => at > 0),
        ItemType.values.map((other) => other == kind),
      );
      await unmountAndClose(tester, db);
    });
  }

  testWidgets('titles of several kinds are told apart', (tester) async {
    answer = (url) async => MManga(
      name: 'Title',
      link: url,
      chapters: [
        for (final n in [2, 1]) MChapter(name: 'Chapter $n', url: '/$n'),
      ],
    );
    await open(
      tester,
      ['A', 'A', 'A'],
      kinds: [ItemType.anime, ItemType.manga, ItemType.novel],
    );
    final said = find.text('2 new chapters in 2 titles\n1 new episode');
    await pumpUntil(tester, () => said.evaluate().isNotEmpty);
    await settle(tester);
    await unmountAndClose(tester, db);
  });

  testWidgets('what failed is said where one is, and shown when asked for', (
    tester,
  ) async {
    await open(tester, ['Gone']);
    final said = find.textContaining("1 title couldn't be updated");
    await pumpUntil(tester, () => said.evaluate().isNotEmpty);
    expect(find.byType(Dialog), findsNothing);
    await settle(tester);
    await tester.tap(find.text('Update errors'));
    await settle(tester);
    expect(find.text('Title 1'), findsOneWidget);
    await unmountAndClose(tester, db);
  });

  testWidgets('without a network nothing is asked for', (tester) async {
    links = ['none'];
    await open(tester, ['A']);
    await settle(tester);
    expect(find.text('No internet'), findsOneWidget);
    expect(asked, isEmpty);
    await unmountAndClose(tester, db);
  });

  testWidgets('a connection lost ends the update and is no title\'s failure', (
    tester,
  ) async {
    answer = (url) async {
      links = ['none'];
      throw Exception('Failed host lookup');
    };
    await open(tester, ['A', 'A', 'A']);
    await pumpUntil(
      tester,
      () => find.text('No internet').evaluate().isNotEmpty,
    );
    await settle(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.text('Update')),
    );
    final failed = container.read(updateErrorsProvider);
    await unmountAndClose(tester, db);
    expect(asked, ['/Title 1']);
    expect(failed, isEmpty);
  });

  testWidgets('titles whose site wants a person wait, and then go on', (
    tester,
  ) async {
    check = 'https://a.tv/api';
    await open(tester, ['A', 'A', 'A']);
    await pumpUntil(
      tester,
      () => find.text('3 titles wait').evaluate().isNotEmpty,
    );
    expect(asked, ['/Title 1']);
    expect(find.textContaining("couldn't be updated"), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.text('Update')),
    );
    expect(container.read(updateErrorsProvider), hasLength(3));

    check = null;
    asked.clear();
    answer = (url) async => MManga(name: 'Title', link: url);
    siteChecks.pass('https://a.tv/api');
    await pumpUntil(
      tester,
      () => asked.length == 3 && !container.read(libraryUpdateProvider),
    );
    await settle(tester);
    expect(asked, ['/Title 1', '/Title 2', '/Title 3']);
    expect(find.textContaining('wants a check'), findsNothing);
    expect(container.read(updateErrorsProvider), isEmpty);
    await unmountAndClose(tester, db);
  }, variant: onIPhone);
}
