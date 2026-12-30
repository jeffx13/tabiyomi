import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/book_reader/story/story_summaries.dart';
import 'package:mangayomi/modules/book_reader/story/story_text.dart';
import 'package:mangayomi/providers/learning_provider.dart';
import 'package:mangayomi/services/chapter_cache.dart';

import '../../support/pump_until.dart';
import '../../support/test_paths.dart';
import 'reader_harness.dart';

void main() {
  useReader();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  List<Map> answers(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    const lookup = MethodChannel('com.kodjodevf.mangayomi.lookup');
    const ask = MethodChannel('com.kodjodevf.mangayomi.lookup.ask');
    final sent = <Map>[];
    messenger.setMockMethodCallHandler(
      lookup,
      (call) async => call.method == 'askAvailability' ? 'available' : null,
    );
    // Flutter's mock stream handler can end only once
    messenger.setMockMethodCallHandler(ask, (call) async {
      if (call.method != 'listen') return null;
      sent.add(call.arguments as Map);
      Timer(const Duration(milliseconds: 100), () {
        for (final said in [
          ask.codec.encodeSuccessEnvelope('A girl of the harbor.'),
          null,
        ]) {
          unawaited(messenger.handlePlatformMessage(ask.name, said, null));
        }
      });
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(lookup, null);
      messenger.setMockMethodCallHandler(ask, null);
    });
    return sent;
  }

  journey('The story so far and Who is this? go to the model with the text '
      'up to the page', (tester) async {
    final sent = answers(tester);
    final page = await open(tester, 1, options: '{"askService":"device"}');
    ProviderScope.containerOf(reader(tester).context)
        .read(learningProvider.notifier)
        .set((o) => o.askStory = true);
    page.send('ready');
    await settle(tester);
    page
      ..story = {
        'index': 0,
        'cfi': 'epubcfi(/6/2!/4/2:5)',
        'sections': [
          [0, 'The harbor was dark. Ann came down the steps.', 90],
        ],
      }
      ..send('opened', opened)
      ..show(0, 0, 'navigation');
    await settle(tester);

    page.send('chrome');
    await settle(tester);
    await tester.tap(find.byTooltip('More'));
    await settle(tester);
    await tester.tap(find.text('The story so far'));
    await pumpUntil(tester, () => sent.isNotEmpty);
    await settle(tester);

    expect(find.text('Up to “Chapter 1”'), findsOneWidget);
    expect(find.textContaining('A girl of the harbor.'), findsOneWidget);
    expect(sent.single['full'], contains('Ann came down the steps.'));
    await tester.tapAt(const Offset(20, 20));
    await settle(tester);

    page.send('lookup', {
      'text': 'Ann',
      'context': 'Ann came down the steps.',
      'lang': 'en',
      'index': 0,
      'ask': true,
      'top': 100.0,
      'bottom': 120.0,
    });
    await settle(tester);
    sent.clear();
    await tester.tap(find.text('Who is this?'));
    await settle(tester);
    expect(sent.single['full'], contains('Ann came down the steps.'));
    expect(sent.single['full'], contains('Who or what is "Ann"?'));
    await tester.tapAt(const Offset(20, 20));
    await settle(tester);
  });

  for (final incognito in [false, true]) {
    journey('the story of a web novel is told of the chapters a filter hides '
        'too${incognito ? ', and not kept in incognito' : ''}', (tester) async {
      useTestFolders();
      final sent = answers(tester);
      final page = await open(
        tester,
        3,
        options: '{"askService":"device"}',
        incognito: incognito,
        prepare: () async {
          db.writeTxnSync(() {
            db.settings.putSync(
              db.settings.getSync(227)!
                ..chapterFilterUnreadList = [
                  ChapterFilterUnread(mangaId: 1, type: 1),
                ],
            );
            db.chapters.putAllSync([
              for (final id in [1, 2]) stored(id)..isRead = true,
            ]);
          });
          for (final id in [1, 2]) {
            await ChapterCache().keepText(
              stored(id),
              '<p>What came in chapter $id.</p>',
            );
          }
        },
      );
      ProviderScope.containerOf(reader(tester).context)
          .read(learningProvider.notifier)
          .set((o) => o.askStory = true);
      page.send('ready');
      await settle(tester);
      page
        ..story = {
          'index': 0,
          'cfi': 'epubcfi(/6/2!/4/2:5)',
          'sections': [
            [0, 'Ann came home.${incognito ? ' Late.' : ''}', 90],
          ],
        }
        ..send('opened', {
          ...opened,
          'sectionIds': ['0'],
          'linear': [true],
          'starts': [0, 1],
        })
        ..show(0, 0, 'navigation');
      await settle(tester);
      page.send('chrome');
      await settle(tester);
      await tester.tap(find.byTooltip('More'));
      await settle(tester);
      await tester.tap(find.text('The story so far'));
      await pumpUntil(tester, () => sent.isNotEmpty);
      await settle(tester);

      expect(find.text('Up to “Chapter 3”'), findsOneWidget);
      final said = sent.single['full'] as String;
      for (final told in [
        'What came in chapter 1.',
        'What came in chapter 2.',
        'Ann came home.',
      ]) {
        expect(said, contains(told));
      }
      StorySummary? kept;
      for (var i = 0; i < (incognito ? 10 : 500) && kept == null; i++) {
        await tester.pump();
        kept = await tester.runAsync<StorySummary?>(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return StorySummaries.of('1', 'en');
        });
      }
      expect(kept?.section, incognito ? null : 3);
      await tester.tapAt(const Offset(20, 20));
      await settle(tester);
    });
  }
}
