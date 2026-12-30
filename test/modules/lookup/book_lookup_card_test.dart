import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/lookup/book_lookup.dart';
import 'package:mangayomi/modules/lookup/book_lookup_card.dart';
import 'package:mangayomi/modules/lookup/lookup_card_parts.dart';
import 'package:mangayomi/modules/lookup/lookup_http.dart';
import 'package:mangayomi/modules/lookup/lookup_keys.dart';
import 'package:mangayomi/modules/lookup/lookup_sources.dart';
import 'package:mangayomi/modules/lookup/lookup_translate.dart';
import 'package:mangayomi/modules/lookup/tappable_text.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';
import 'package:mangayomi/repositories/lookup_history_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

import '../../support/fake_speech_engine.dart';
import '../../support/platform.dart';
import '../../support/pump_until.dart';
import '../../support/contrast.dart';
import '../../support/shots.dart';
import '../../support/test_app.dart';
import '../../support/titles.dart';
import 'dictionary_fixtures.dart';
import 'card_frames.dart';

const cases = [
  Shot('youdao', 'coaches', coachesSentence),
  Shot('youdao-more', 'coaches', coachesSentence, action: 'more'),
  Shot(
    'translate',
    'coaches',
    coachesSentence,
    side: 'translate',
    action: 'explain',
  ),
  Shot(
    'translate-low',
    'cyclers',
    'The cyclers raced past the inn before dawn.',
    line: 19,
    theme: night,
    side: 'translate',
  ),
  Shot('phrase', 'took', plane, theme: night),
  Shot('saved-before', 'took', plane, theme: paper, action: 'saved'),
  Shot('phrase-opened', 'took', plane, theme: night, action: 'chip'),
  Shot('collins', 'perceived', perceivedSentence, theme: paper),
  Shot('past-form', 'barreled', 'The whisky was barreled in oak.'),
  Shot('bing', 'perceived', perceivedSentence, dictionary: 'bing'),
  Shot('cambridge', 'coaches', coachesSentence, dictionary: 'cambridge'),
  Shot(
    'cambridge-zh',
    'perceived',
    perceivedSentence,
    theme: paper,
    dictionary: 'cambridge-zh',
  ),
  Shot(
    'longman',
    'coaches',
    coachesSentence,
    theme: night,
    dictionary: 'longman',
  ),
  Shot('vocabulary', 'perceived', perceivedSentence, dictionary: 'vocabulary'),
  Shot(
    'vocabulary-word',
    'perceived',
    perceivedSentence,
    dictionary: 'vocabulary',
    action: 'word',
  ),
  Shot(
    'ios-dictionary',
    'perceived',
    perceivedSentence,
    theme: night,
    dictionary: 'apple',
  ),
  Shot('passage', passage, passage),
  Shot('same-language', passage, passage, into: 'en'),
  Shot(
    'second-language',
    passage,
    passage,
    theme: night,
    into: 'en',
    second: 'zh-Hans',
  ),
  Shot(
    'deepl-no-key',
    'coaches',
    coachesSentence,
    theme: paper,
    side: 'translate',
    translator: 'deepl',
  ),
  Shot(
    'apple-download',
    'cyclers',
    'The cyclers raced past the inn before dawn.',
    side: 'translate',
    translator: 'apple',
  ),
  Shot('unreachable', 'xyzzy', 'He said xyzzy and nothing happened.'),
  Shot('large-text', 'perceived', perceivedSentence, theme: paper, scale: 1.35),
  Shot(
    'azure-no-key',
    'coaches',
    coachesSentence,
    side: 'translate',
    translator: 'azure',
  ),
  Shot('long-word', 'disappointment', longSentence),
  Shot('landscape', 'coaches', coachesSentence, line: 1, size: landscape),
  Shot('chinese', '投靠', '他只好去投靠远方的亲戚。'),
  Shot('chinese-more', '投靠', '他只好去投靠远方的亲戚。', theme: night, action: 'more'),
  Shot('chinese-older', '东厂', '东厂的人来了。', theme: paper),
  Shot('chinese-name', '青云寺', '他在青云寺住了三年。', theme: night),
  Shot('chinese-none', '老亲戚家族', '那是老亲戚家族的事。', words: ['亲戚', '家族']),
  Shot('stand-in', 'perceived', perceivedSentence, dictionary: 'longman'),
  Shot(
    'dictionaries',
    'perceived',
    perceivedSentence,
    theme: night,
    dictionary: 'longman',
    action: 'list',
  ),
  Shot(
    'dictionaries-large',
    'perceived',
    perceivedSentence,
    theme: paper,
    dictionary: 'longman',
    action: 'list',
    scale: 1.35,
  ),
  Shot(
    'translators',
    'coaches',
    coachesSentence,
    theme: night,
    side: 'translate',
    service: 'groq',
    action: 'last',
  ),
  Shot('more', 'coaches', coachesSentence, theme: paper, action: 'menu'),
  Shot('more-top', 'coaches', coachesSentence, line: 19, action: 'menu'),
  Shot('longer-word', 'incomprehensibility', longerSentence, theme: night),
  Shot('longest-word', longestWord, 'He had $longestWord for years.'),
  Shot(
    'longest-large',
    longestWord,
    'He had $longestWord for years.',
    theme: paper,
    scale: 1.35,
  ),
  Shot(
    'three-words',
    'extraordinarily disproportionate punishment',
    threeSentence,
  ),
  Shot('chinese-long', '不分青红皂白地', '他不分青红皂白地骂了他一顿。', theme: paper),
  Shot('passage-more', passage, passage, theme: paper, action: 'more'),
  Shot('landscape-passage', passage, passage, line: 1, size: landscape),
  Shot(
    'landscape-long',
    longestWord,
    'He had $longestWord for years.',
    line: 1,
    theme: night,
    size: landscape,
  ),
  Shot(
    'refused',
    'barreled',
    'The whisky was barreled in oak.',
    dictionary: 'longman',
  ),
  Shot('suggestions', 'accomodate', 'The inn could accomodate them.'),
  Shot(
    'all-off',
    'coaches',
    coachesSentence,
    off: true,
    action: 'dictionary',
    theme: paper,
  ),
];

Future<void> _warm(List<Shot> shots) async {
  void ignore(Object _) {}
  await Future.wait([
    for (final s in shots) ...[
      lookUpEntry(
        lookupTerm(s.text),
        'en',
        BookReaderOptions()
          ..dictionaryOrder = {
            'en': [s.dictionary],
          },
      ).then((_) {}, onError: ignore),
      translateWith(
        s.translator,
        s.sentence,
        lang: 'en',
        target: 'zh-Hans',
        o: BookReaderOptions(),
        focus: lookupTerm(s.text),
      ).then((_) {}, onError: ignore),
    ],
  ]);
}

Future<void> _tapWord(WidgetTester tester, Finder within, String word) async {
  final text = find
      .descendant(of: within, matching: find.byType(TappableText))
      .evaluate()
      .map((e) => e.widget as TappableText)
      .where((t) => t.text.contains(' $word '))
      .firstOrNull;
  if (text == null && live) return;
  if (text == null) throw StateError('no "$word" to tap');
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.byWidget(text), matching: find.byType(RichText)),
  );
  final at = text.text.indexOf(' $word ') + 1;
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: at, extentOffset: at + word.length),
      )
      .first;
  await tester.tapAt(paragraph.localToGlobal(box.toRect().center));
}

class _Found extends Finder {
  _Found(this.element);

  final Element element;

  @override
  String get description => '$element';

  @override
  Iterable<Element> get allCandidates => [element];

  @override
  Iterable<Element> findInCandidates(Iterable<Element> candidates) =>
      candidates;
}

void main() {
  useCards();

  testWidgets('every state of the card builds on a phone', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.kodjodevf.mangayomi.lookup'),
          answerAsIphone,
        );
    const columns = 6;
    final portrait = cases.where((s) => s.size == phone).length;
    useScreen(
      tester,
      Size(
        columns * (phone.width + shotGap) + shotGap,
        ((portrait / columns).ceil() + 1) *
                (phone.height + shotLabel + shotGap) +
            landscape.height +
            shotLabel +
            3 * shotGap,
      ),
    );
    if (live) {
      HttpOverrides.global = null;
      await tester.runAsync(() => _warm(cases));
    }
    final keys = [for (final s in cases) ValueKey(s.name)];
    const sheet = ValueKey('sheet');
    await tester.pumpWidget(
      shotApp(
        shotGrid(sheet, [
          for (final (i, s) in cases.indexed) (s.name, cardFrame(s, keys[i])),
        ]),
      ),
    );
    await advance(tester);
    expect(find.byType(BookLookupCard), findsNWidgets(cases.length));
    final frames = {
      for (final s in cases)
        s.name: _Found(tester.element(find.byKey(ValueKey(s.name)))),
    };
    Finder inFrame(String name, Finder f) =>
        find.descendant(of: frames[name]!, matching: f);
    for (final s in cases) {
      switch (s.action) {
        case 'more':
          final more = inFrame(s.name, find.byType(LookupMore)).last;
          await tester.ensureVisible(more);
          await tester.pump();
          await tester.tap(more);
        case 'chip':
          await tester.tap(
            inFrame(s.name, find.text('take off')),
            warnIfMissed: false,
          );
        case 'word':
          await _tapWord(tester, find.byKey(ValueKey(s.name)), 'aware');
        case 'list':
          await tester.tap(inFrame(s.name, find.byType(LookupPill)).first);
        case 'last':
          await tester.tap(inFrame(s.name, find.byType(LookupPill)).last);
        case 'menu':
          await tester.tap(inFrame(s.name, find.byTooltip('Show menu')));
        case 'dictionary':
          await tester.tap(inFrame(s.name, find.text('Dictionary')));
        case 'saved':
          await tester.tap(inFrame(s.name, find.text('Already saved')));
        case 'explain':
          final line = inFrame(s.name, find.text('Ask AI what it means here'));
          await tester.ensureVisible(line);
          await tester.pump();
          await tester.tap(line);
      }
    }
    await advance(tester, times: 6);
    if (shots case final dir?) {
      for (final (i, s) in cases.indexed) {
        await saveShot(tester, keys[i], '$dir/${s.name}.png');
      }
      await saveShot(tester, sheet, '$dir/sheet.png');
    }
    if (!live) {
      expect(unreadable(find.byType(BookLookupCard)), isEmpty);
      expect(
        unreadable(find.byWidgetPredicate((w) => w is PopupMenuItem)),
        isEmpty,
      );
      Rect rect(String name, Finder f) => tester.getRect(inFrame(name, f));
      expect(
        rect('youdao', find.textContaining('n. 长途大巴')).top,
        lessThan(rect('youdao', find.textContaining('n. 四轮大马车')).top),
      );
      final marked = inFrame(
        'youdao',
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'In this sentence',
        ),
      );
      for (final text in ['4', 'n. 四轮大马车']) {
        expect(
          find.descendant(of: marked, matching: find.textContaining(text)),
          findsOneWidget,
        );
      }
      expect(inFrame('youdao', find.textContaining('旅客车厢')), findsNothing);
      expect(
        inFrame('youdao-more', find.textContaining('旅客车厢')),
        findsOneWidget,
      );
      expect(
        tester.getRect(marked).bottom,
        lessThanOrEqualTo(rect('youdao', find.byType(LookupSides)).top),
      );
      final card = find.byType(BookLookupCard);
      expect(
        rect('youdao', card).bottom,
        tester.getRect(find.byKey(const ValueKey('youdao'))).bottom,
      );
      expect(
        rect('translate-low', card).top,
        tester.getRect(find.byKey(const ValueKey('translate-low'))).top,
      );
      final youdao = find
          .descendant(
            of: inFrame('youdao', card),
            matching: find.byType(DecoratedBox),
          )
          .first;
      expect(
        tester.getRect(youdao).height,
        lessThanOrEqualTo(phone.height * 0.4),
      );
      expect(inFrame('youdao-more', find.text('Less')), findsOneWidget);
      expect(inFrame('translate', find.text('马车')), findsOneWidget);
      expect(
        inFrame('translate', find.text('In this sentence')),
        findsOneWidget,
      );
      expect(inFrame('translate', find.textContaining('不是教练')), findsOneWidget);
      expect(inFrame('phrase', find.text('take off')), findsOneWidget);
      for (final name in ['phrase-opened', 'vocabulary-word']) {
        expect(inFrame(name, find.byTooltip('Back')), findsOneWidget);
      }
      expect(
        inFrame('phrase-opened', find.byTooltip('Save to Vocabulary')),
        findsOneWidget,
      );
      expect(
        inFrame('vocabulary-word', find.byTooltip('Save to Vocabulary')),
        findsNothing,
      );
      expect(
        inFrame('passage', find.byTooltip('Save to Vocabulary')),
        findsNothing,
      );
      expect(inFrame('ios-dictionary', find.text('Thesaurus')), findsOneWidget);
      for (final (name, note) in [
        ('cambridge', 'plural · third person singular of coach'),
        ('cambridge-zh', 'past tense of perceive'),
        ('longman', 'plural · third person singular of coach'),
      ]) {
        expect(inFrame(name, find.text(note)), findsOneWidget);
      }
      double top(Finder f) => rect('past-form', f).top;
      final note = find.text('past tense · past participle of barrel');
      expect(top(find.textContaining('桶装的')), lessThan(top(note)));
      expect(top(note), lessThan(top(find.textContaining('装桶，把'))));
      expect(inFrame('cambridge', find.text('B1')), findsOneWidget);
      expect(
        inFrame('cambridge-zh', find.textContaining('认为')),
        findsOneWidget,
      );
      expect(inFrame('longman', find.text('HELP FOR EXAM')), findsOneWidget);
      expect(inFrame('passage', find.textContaining('河边')), findsOneWidget);
      expect(
        inFrame('second-language', find.textContaining('河边')),
        findsOneWidget,
      );
      expect(
        inFrame('second-language', find.widgetWithText(LookupPill, '简体中文')),
        findsOneWidget,
      );
      expect(
        inFrame('same-language', find.textContaining('already in English')),
        findsOneWidget,
      );
      expect(
        inFrame('same-language', find.text('Second language')),
        findsOneWidget,
      );
      expect(inFrame('phrase', find.text('Already saved')), findsOneWidget);
      expect(inFrame('youdao', find.text('Already saved')), findsNothing);
      expect(inFrame('phrase', find.textContaining('a day')), findsNothing);
      for (final text in ['It will take a day.', 'Emma', 'need time']) {
        final shown = find.textContaining(text);
        expect(inFrame('saved-before', shown), findsOneWidget);
      }
      expect(
        inFrame('deepl-no-key', find.textContaining('DeepL needs your key')),
        findsOneWidget,
      );
      expect(
        inFrame('deepl-no-key', find.text('Try Google Translate')),
        findsOneWidget,
      );
      expect(inFrame('apple-download', find.text('Download')), findsOneWidget);
      expect(
        inFrame('unreachable', find.textContaining('No answer from Youdao')),
        findsOneWidget,
      );
      expect(inFrame('chinese', find.textContaining('tóukào')), findsOneWidget);
      expect(inFrame('chinese', find.text('规范词典')), findsOneWidget);
      expect(inFrame('chinese', find.textContaining('投奔依靠')), findsOneWidget);
      expect(
        inFrame('chinese-more', find.textContaining('投靠亲戚')),
        findsOneWidget,
      );
      expect(inFrame('chinese-older', find.text('國語辭典')), findsOneWidget);
      expect(
        inFrame('chinese-older', find.textContaining('宦官')),
        findsOneWidget,
      );
      expect(
        inFrame('chinese-name', find.textContaining('山中的一座古寺')),
        findsOneWidget,
      );
      final opened = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/url_launcher'),
            (call) async {
              opened.add('${(call.arguments as Map)['url']}');
              return true;
            },
          );
      await tester.tap(inFrame('chinese', find.byTooltip('Show menu')));
      await advance(tester, times: 4);
      await tester.tap(inFrame('chinese', find.text('Search on Google')));
      await advance(tester, times: 4);
      expect(opened.map(Uri.parse).single.queryParameters, {'q': '投靠'});
      final definition = tester.renderObject<RenderParagraph>(
        inFrame('chinese', find.textContaining('投奔依靠', findRichText: true)),
      );
      final at = definition.text.toPlainText().indexOf('靠');
      final box = definition
          .getBoxesForSelection(
            TextSelection(baseOffset: at, extentOffset: at + 1),
          )
          .single
          .toRect();
      await tester.tapAt(
        definition.localToGlobal(box.centerRight + const Offset(40, 0)),
      );
      await advance(tester, times: 6);
      expect(inFrame('chinese', find.text('依靠')), findsNothing);
      await tester.tapAt(definition.localToGlobal(box.center));
      await advance(tester, times: 6);
      expect(inFrame('chinese', find.text('依靠')), findsOneWidget);
      expect(inFrame('chinese', find.textContaining('yīkào')), findsOneWidget);
      expect(inFrame('chinese', find.byTooltip('Back')), findsOneWidget);
      expect(
        inFrame(
          'chinese-none',
          find.textContaining('None of the dictionaries'),
        ),
        findsOneWidget,
      );
      final chips = tester.widgetList<LookupChip>(
        inFrame('chinese-none', find.byType(LookupChip)),
      );
      expect(
        [for (final c in chips) c.label],
        ['亲戚', '家族', '老', '亲', '戚', '家', '族'],
      );
      expect(
        inFrame('stand-in', find.text('Not in Longman. From Youdao:')),
        findsOneWidget,
      );
      expect(
        inFrame(
          'refused',
          find.text('Longman refused the request. From Youdao:'),
        ),
        findsOneWidget,
      );
      Finder row(String name, String text) => find.ancestor(
        of: inFrame(name, find.text(text)),
        matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
      );
      Finder on(Finder row) => find.descendant(
        of: row,
        matching: find.byIcon(Symbols.check_rounded),
      );
      expect(on(row('dictionaries', 'Youdao')), findsOneWidget);
      expect(on(row('dictionaries', 'Bing')), findsNothing);
      expect(
        find.descendant(
          of: row('dictionaries', 'Longman'),
          matching: find.text('no entry'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row('dictionaries', 'Offline dictionary'),
          matching: find.byIcon(Symbols.download_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(row('dictionaries', 'Bing'));
      await advance(tester, times: 6);
      expect(
        inFrame('dictionaries', find.widgetWithText(LookupPill, 'Bing')),
        findsOneWidget,
      );
      expect(
        inFrame('dictionaries', find.textContaining('Not in Longman. From')),
        findsNothing,
      );
      final options = ProviderScope.containerOf(
        tester.element(inFrame('dictionaries', card)),
      ).read(bookReaderOptionsProvider);
      expect(dictionaryList(options, 'en').take(2), ['bing', 'longman']);
      final below = rect('more', card).top;
      await tester.tap(inFrame('more', find.text('Move the card to the top')));
      await advance(tester, times: 6);
      expect(rect('more', card).top, lessThan(below));
      expect(
        ProviderScope.containerOf(tester.element(inFrame('more', card)))
            .read(bookReaderOptionsProvider)
            .lookupEdge,
        'top',
      );
      expect(
        inFrame('suggestions', find.text('Did you mean:')),
        findsOneWidget,
      );
      expect(
        inFrame('suggestions', find.widgetWithText(LookupChip, 'accommodate')),
        findsOneWidget,
      );
      expect(
        inFrame('all-off', find.textContaining('switched off')),
        findsOneWidget,
      );
      await tester.tap(
        inFrame('longman', find.byTooltip('Save to Vocabulary')),
      );
      await advance(tester, times: 6);
      expect(words.saved.single.dictionary, 'longman');
      words.saved.clear();
      await tester.tap(
        inFrame('unreachable', find.byTooltip('Save to Vocabulary')),
      );
      await advance(tester, times: 6);
      await tester.pump(const Duration(seconds: 5));
      expect(words.saved.map((w) => (w.word, w.meaning)), [
        ('xyzzy', '[xyzzy]'),
      ]);
    }
    // Live answers leave keep-alive timers that outlive the test
    if (live) lookupClient.close();
  }, variant: onIPhone);

  testWidgets('a word nothing answers for is kept without a meaning', (
    tester,
  ) async {
    useScreen(tester, phone);
    words.saved.clear();
    Future<void> lookUp(String key) async {
      await tester.pumpWidget(
        shotApp(
          cardFrame(
            const Shot(
              '',
              unansweredWord,
              'He said qqnone and nothing happened.',
            ),
            ValueKey(key),
          ),
        ),
      );
      await advance(tester, times: 6);
    }

    Future<void> wait() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(seconds: 5));
        await advance(tester, times: 1);
      }
    }

    await lookUp('first');
    await tester.tap(find.byTooltip('Save to Vocabulary'));
    await tester.pump();
    expect(words.saved.map((w) => w.word), [unansweredWord]);
    await wait();
    expect(words.saved.map((w) => (w.word, w.meaning)), [(unansweredWord, '')]);
    answering = true;
    await lookUp('second');
    await wait();
    expect(words.saved.last.meaning, '[$unansweredWord]');
    await closeCard(tester);
    words.found = null;
  });

  testWidgets('Retry asks a failed translation again too', (tester) async {
    useScreen(tester, phone);
    const word = '${unansweredWord}s';
    answering = false;
    await tester.pumpWidget(
      shotApp(
        cardFrame(
          const Shot('', word, 'He said $word and nothing happened.'),
          const ValueKey('again'),
        ),
      ),
    );
    await runOut(tester);
    expect(find.text('[$word]'), findsNothing);
    answering = true;
    await tester.tap(find.text('Retry'));
    await runOut(tester);
    expect(find.text('[$word]'), findsOneWidget);
    await closeCard(tester);
  });

  testWidgets('every word looked up is kept with its first meaning', (
    tester,
  ) async {
    useScreen(tester, phone);
    final history = _History();
    final was = lookupHistoryRepository;
    lookupHistoryRepository = history;
    addTearDown(() => lookupHistoryRepository = was);
    await tester.pumpWidget(
      shotApp(
        cardFrame(
          const Shot('', 'coaches', coachesSentence),
          const ValueKey('history'),
        ),
      ),
    );
    await advance(tester);
    expect(history.words.keys, ['coaches']);
    expect(history.words['coaches'], isNotEmpty);
  });

  testWidgets('a word taken off the list comes back whole', (tester) async {
    useScreen(tester, phone);
    words.saved.clear();
    await tester.pumpWidget(
      shotApp(
        cardFrame(
          const Shot('', 'coaches', coachesSentence),
          const ValueKey('undo'),
        ),
      ),
    );
    await advance(tester);
    Future<void> tap(Finder what) async {
      await tester.tap(what);
      await advance(tester, times: 4);
    }

    await tap(find.byTooltip('Save to Vocabulary'));
    final word = words.saved.single..note = 'kept by hand';
    for (final back in [
      () => find.text('Undo'),
      () => find.byTooltip('Save to Vocabulary'),
    ]) {
      await tap(find.byTooltip('Remove from Vocabulary'));
      expect(words.saved, isEmpty);
      word.meaning = '';
      await tap(back());
      expect(words.saved.single, same(word));
      expect(word.meaning, isNotEmpty);
      expect(find.byTooltip('Remove from Vocabulary'), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 60));
    words.saved.clear();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the translation side spends a key only when asked', (
    tester,
  ) async {
    useScreen(tester, phone);
    asked.clear();
    reply = '{"translation": "one", "sentence": "two", "here": "three"}';
    addTearDown(() => reply = null);
    await tester.pumpWidget(
      shotApp(
        cardFrame(
          const Shot(
            '',
            'phaetons',
            'The phaetons stood outside.',
            side: 'translate',
            service: 'groq',
          ),
          const ValueKey('spend'),
        ),
      ),
    );
    await advance(tester);
    expect(asked, isEmpty);
    ProviderScope.containerOf(tester.element(find.byType(BookLookupCard)))
        .read(bookReaderOptionsProvider.notifier)
        .set((o) => o.askModels = {'groq': 'picked-since'});
    await advance(tester);
    final line = find.text('Ask AI what it means here');
    await tester.ensureVisible(line);
    await tester.pump();
    await tester.tap(line);
    await advance(tester);
    expect(asked.single['model'], 'picked-since');
    expect(line, findsNothing);
    expect(find.text('three'), findsOneWidget);
    await closeCard(tester);
  });

  testWidgets('a key typed for the translator asks it again', (tester) async {
    useScreen(tester, phone);
    await tester.pumpWidget(
      shotApp(
        cardFrame(
          const Shot(
            '',
            'coaches',
            coachesSentence,
            side: 'translate',
            translator: 'deepl',
          ),
          const ValueKey('key'),
        ),
      ),
    );
    await advance(tester);
    expect(find.textContaining('DeepL needs your key'), findsOneWidget);
    unawaited(LookupKeys.set(LookupKeys.deepl, 'typed:fx'));
    await advance(tester, times: 6);
    expect(find.textContaining('DeepL needs your key'), findsNothing);
    expect(find.text('长途大巴'), findsWidgets);
    unawaited(LookupKeys.set(LookupKeys.deepl, ''));
    await closeCard(tester);
  });

  testWidgets('a model at its limit goes on by itself', (tester) async {
    useScreen(tester, phone);
    asked.clear();
    addTearDown(() => reply = refusal = null);
    refusal =
        'Rate limit reached for model `m` on output tokens per minute '
        '(OTPM): Limit 1000, Used 900, Requested 500. Please try again in 1s.';
    await tester.pumpWidget(
      shotApp(
        cardFrame(
          const Shot(
            '',
            'I began to cry. I bawled like a baby.',
            'I began to cry. I bawled like a baby.',
            side: 'translate',
            translator: 'ai',
            service: 'groq',
          ),
          const ValueKey('limit'),
        ),
      ),
    );
    await advance(tester);
    expect(
      find.text('Groq allows this model 1,000 tokens a minute.'),
      findsOneWidget,
    );
    expect(find.text('Continues in 1 s.'), findsOneWidget);
    expect(find.text('Other model'), findsOneWidget);
    expect(find.text('Other translator'), findsOneWidget);
    expect(asked, hasLength(1));
    refusal = null;
    reply = '{"text": "我开始哭了。"}';
    await pumpUntil(tester, () => asked.length > 1, what: 'the next request');
    await advance(tester);
    expect(asked, hasLength(2));
    expect(find.text('我开始哭了。'), findsOneWidget);
    await closeCard(tester);
  });

  testWidgets('its button copies the selected text on either side', (
    tester,
  ) async {
    useScreen(tester, phone);
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const passage = 'I began to cry. I bawled like a baby.';
    for (final side in ['translate', 'ask']) {
      await tester.pumpWidget(
        shotApp(
          cardFrame(
            Shot('', passage, passage, side: side, atOnce: false),
            ValueKey('copy-$side'),
          ),
        ),
      );
      await advance(tester, times: 6);
      await tester.tap(find.byIcon(Symbols.content_copy_rounded).first);
      await advance(tester);
    }
    expect(copied, [passage, passage]);
    await closeCard(tester);
  });

  testWidgets('a word saved from this very sentence shows its note', (
    tester,
  ) async {
    useScreen(tester, phone);
    addTearDown(() => words.found = null);
    Future<void> lookUp(String? note) async {
      words.found = VocabularyWord(
        word: 'coaches',
        sentence: coachesSentence,
        bookTitle: 'Emma',
        note: note,
      );
      await tester.pumpWidget(
        shotApp(
          cardFrame(
            const Shot('', 'coaches', coachesSentence),
            ValueKey('note-$note'),
          ),
        ),
      );
      await advance(tester, times: 6);
    }

    await lookUp(null);
    expect(find.text('Already saved'), findsNothing);
    await lookUp('The old kind, with horses.');
    await tester.tap(find.text('Already saved'));
    await advance(tester);
    expect(find.text('The old kind, with horses.'), findsOneWidget);
    expect(find.text('Emma'), findsOneWidget);
    expect(find.byType(SavedSentence), findsNothing);
    await closeCard(tester);
  });

  testWidgets('a keyed translator marks the sense once its side was opened', (
    tester,
  ) async {
    useScreen(tester, phone);
    unawaited(LookupKeys.set(LookupKeys.deepl, 'typed:fx'));
    addTearDown(() => LookupKeys.set(LookupKeys.deepl, ''));
    deeplAsked = 0;
    await tester.pumpWidget(
      shotApp(
        cardFrame(
          const Shot(
            '',
            'coaches',
            'Both coaches were late.',
            translator: 'deepl',
          ),
          const ValueKey('mark'),
        ),
      ),
    );
    await advance(tester, times: 6);
    final marked = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'In this sentence',
    );
    expect((marked.evaluate().length, deeplAsked), (0, 0));
    await tester.tap(find.text('Translate'));
    await advance(tester, times: 6);
    final spent = deeplAsked;
    expect(spent, greaterThan(0));
    await tester.tap(find.text('Dictionary'));
    await advance(tester, times: 6);
    expect((marked.evaluate().length, deeplAsked), (1, spent));
    await closeCard(tester);
  });

  testWidgets('a new word, or a change of the dictionaries, starts over', (
    tester,
  ) async {
    useScreen(tester, phone);
    answering = false;
    Widget card(String word) => shotApp(
      cardFrame(Shot('', word, 'The $word were late.'), const ValueKey('new')),
    );
    await tester.pumpWidget(card('chariots'));
    await advance(tester, times: 6);
    final senses = find.textContaining('长途汽车', findRichText: true);
    expect(senses, findsWidgets);

    await tester.tap(find.byType(LookupPill));
    await advance(tester, times: 4);
    await tester.tap(find.text('Bing').last);
    await advance(tester, times: 4);
    final options = ProviderScope.containerOf(
      tester.element(find.byType(BookLookupCard)),
    ).read(bookReaderOptionsProvider.notifier);
    for (final off in [
      ['en:cambridge'],
      <String>[],
    ]) {
      options.set((o) => o.dictionariesOff = off);
      await advance(tester, times: 4);
    }
    await tester.tap(find.byType(LookupPill));
    await advance(tester, times: 4);
    expect(find.text('Cambridge'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await advance(tester, times: 4);
    expect(senses, findsWidgets);

    await tester.pumpWidget(card('qqnones'));
    expect(senses, findsNothing);
    expect(find.byType(LookupSkeleton), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await runOut(tester);
  });

  testWidgets('a word is not said any more once its card is closed', (
    tester,
  ) async {
    useScreen(tester, phone);
    answering = false;
    final calls = voiceCalls(tester);
    await tester.pumpWidget(
      shotApp(
        cardFrame(
          const Shot('', 'qqnonesuch', 'A qqnonesuch came.'),
          const ValueKey('late'),
        ),
      ),
    );
    await advance(tester);
    await tester.tap(find.byTooltip('Say it'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await runOut(tester);
    expect(calls, isNot(contains('speak')));
  }, variant: onIPhone);

  testWidgets('read aloud that a card made wait goes on after it', (
    tester,
  ) async {
    useScreen(tester, phone);
    voiceCalls(tester);
    final was = NovelTtsService.instance;
    addTearDown(() => NovelTtsService.instance = was);
    final voice = NovelTtsService.instance = NovelTtsService(
      engine: FakeEngine(),
    );
    unawaited(voice.start(const SpeechPart(['One here.', 'Two.'])));
    await tester.pumpWidget(
      shotApp(
        cardFrame(
          const Shot('', 'coaches', coachesSentence),
          const ValueKey('voice'),
        ),
      ),
    );
    await advance(tester);
    expect(voice.state, TtsState.playing);
    await tester.tap(find.byTooltip('Say it'));
    await advance(tester);
    expect(voice.waiting, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect((voice.state, voice.waiting), (TtsState.playing, false));
    unawaited(voice.stop());
    await runOut(tester);
  }, variant: onIPhone);

  test('the term starts after the punctuation around the selection', () {
    BookLookup at(String text, int? place) => BookLookup.fromPage(
      {'text': text, 'context': 'She said “hello”.', 'contextAt': place},
      manga: testManga(
        name: '',
        source: 'local',
        link: '',
        imageUrl: '',
        status: Status.completed,
        favorite: false,
      ),
      row: Chapter(mangaId: 1, name: ''),
    );
    expect(at('“hello”', 9).termAt, 10);
    expect(at(' hello', 8).termAt, 9);
    expect(at('hello', null).termAt, isNull);
  });

  group('a finger on the card', () {
    final card = find
        .descendant(
          of: find.byType(BookLookupCard),
          matching: find.byType(DecoratedBox),
        )
        .first;
    late double rest;
    var closed = 0;
    var clock = Duration.zero;

    Future<void> open(WidgetTester tester, String word, {int line = 2}) async {
      final shot = Shot('', word, 'The $word rattled along.', line: line);
      useScreen(tester, phone);
      closed = 0;
      await tester.pumpWidget(
        shotApp(
          cardFrame(shot, const ValueKey('card'), onClose: () => closed++),
        ),
      );
      await advance(tester);
      rest = tester.getSize(card).height;
    }

    Future<void> go(
      WidgetTester tester,
      TestGesture finger,
      double dy, {
      int frames = 10,
    }) async {
      for (var i = 0; i < frames; i++) {
        clock += const Duration(milliseconds: 16);
        await finger.moveBy(Offset(0, dy / frames), timeStamp: clock);
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<TestGesture> touch(WidgetTester tester, Offset at, int way) async {
      final finger = await tester.startGesture(at);
      await finger.moveBy(Offset(0, (kTouchSlop + 1) * way));
      return finger;
    }

    Future<void> lift(WidgetTester tester, TestGesture finger) async {
      await tester.pump(const Duration(milliseconds: 200));
      await finger.up();
      await tester.pumpAndSettle();
    }

    for (final (edge, word, line) in [
      ('bottom', draggedWords[0], 2),
      ('top', draggedWords[1], 19),
    ]) {
      testWidgets('moves the one at the $edge with it, both ways', (
        tester,
      ) async {
        final away = edge == 'top' ? 1 : -1;
        await open(tester, word, line: line);
        final bounds = tester.getRect(card);
        final handle = edge == 'top'
            ? bounds.bottomCenter - const Offset(0, 12)
            : bounds.topCenter + const Offset(0, 12);
        double height() => tester.getSize(card).height;
        var finger = await touch(tester, handle, away);
        await go(tester, finger, 60.0 * away);
        expect(height(), moreOrLessEquals(rest + 60, epsilon: 1));
        await go(tester, finger, -40.0 * away);
        expect(height(), moreOrLessEquals(rest + 20, epsilon: 1));
        await go(tester, finger, -50.0 * away);
        expect(height(), moreOrLessEquals(rest, epsilon: 1));
        expect(
          (tester.getRect(card).center - bounds.center).dy,
          moreOrLessEquals(-30.0 * away, epsilon: 1),
        );
        await lift(tester, finger);
        expect(tester.getRect(card), bounds);
        expect(closed, 0);
        finger = await touch(tester, handle, away);
        await go(tester, finger, 400.0 * away);
        final tall = height();
        expect(tall, greaterThan(rest + 60));
        expect(tall, lessThanOrEqualTo(phone.height * 0.85));
        await lift(tester, finger);
        expect(height(), moreOrLessEquals(tall, epsilon: 1));
        expect(find.text('Less'), findsOneWidget);
        await tester.tapAt(handle + Offset(0, (tall - rest) * away));
        await tester.pumpAndSettle();
        expect(tester.getRect(card), bounds);
        finger = await touch(tester, handle, -away);
        await go(tester, finger, -100.0 * away);
        await lift(tester, finger);
        expect(closed, 1);
      });
    }

    testWidgets('a tap just past the handle does what one on it does', (
      tester,
    ) async {
      await open(tester, draggedWords[3]);
      await tester.tapAt(tester.getRect(card).topCenter + const Offset(0, 36));
      await tester.pumpAndSettle();
      expect(find.text('Less'), findsOneWidget);
    });

    testWidgets('on its text grows it before the text scrolls', (tester) async {
      await open(tester, draggedWords[2]);
      final text = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(BookLookupCard),
          matching: find.byType(Scrollable),
        ),
      );
      final at = tester.getRect(card).center;
      var finger = await touch(tester, at, -1);
      await go(tester, finger, -30);
      expect(
        tester.getSize(card).height,
        moreOrLessEquals(rest + 30, epsilon: 1),
      );
      expect(text.position.pixels, 0);
      await go(tester, finger, -40, frames: 3);
      await finger.up(timeStamp: clock);
      await tester.pumpAndSettle();
      final tall = tester.getSize(card).height;
      expect(tall, greaterThan(rest + 60));
      finger = await touch(tester, at, 1);
      await go(tester, finger, tall - rest);
      expect(tester.getSize(card).height, moreOrLessEquals(rest, epsilon: 1));
      await lift(tester, finger);
      expect(tester.getSize(card).height, rest);
      expect(find.text('Show all 5 senses'), findsOneWidget);
      expect(closed, 0);
    });
  });

  testWidgets('the card builds at desktop density', (tester) async {
    useScreen(tester, phone);
    const key = ValueKey('desktop');
    await tester.pumpWidget(
      shotApp(cardFrame(cases.first, key), density: ShioriDensity.desktop),
    );
    await advance(tester, times: 4);
    expect(tester.takeException(), isNull);
    expect(find.byType(BookLookupCard), findsOneWidget);
  });
}

class _History extends LookupHistoryRepository {
  final words = <String, String>{};

  @override
  Future<void> looked(String word, String lang, {String meaning = ''}) async {
    if (meaning.isNotEmpty || !words.containsKey(word)) words[word] = meaning;
  }
}
