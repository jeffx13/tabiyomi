import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/modules/lookup/book_lookup_card.dart';
import 'package:mangayomi/modules/lookup/book_lookup.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/book_reader/book_themes.dart';
import 'package:mangayomi/modules/lookup/lookup_sources.dart';
import 'package:mangayomi/modules/lookup/lookup_keys.dart';
import 'package:mangayomi/modules/lookup/lookup_http.dart';
import 'package:mangayomi/modules/lookup/offline_dictionary.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';

import '../../support/shots.dart';
import 'dictionary_fixtures.dart';

const phone = Size(393, 852);
const landscape = Size(852, 393);
final live = Platform.environment['LIVE'] == '1';

const night = 5, white = 0, paper = 1;
const coachesSentence = 'The coaches rattled along the road to the inn.';
const plane = 'The plane took off an hour late.';
const longSentence = 'His disappointment was plain to see.';
const perceivedSentence = 'She perceived a change in his voice.';
const passage = '$coachesSentence And by noon they had reached the river.';
const longerSentence = 'The incomprehensibility of it all.';
const threeSentence =
    'An extraordinarily disproportionate punishment, he said.';
const longestWord = 'pneumonoultramicroscopicsilicovolcanoconiosis';

class Shot {
  const Shot(
    this.name,
    this.text,
    this.sentence, {
    this.line = 2,
    this.theme = white,
    this.side = 'dictionary',
    this.dictionary = 'youdao',
    this.translator = 'google',
    this.action = '',
    this.size = phone,
    this.scale = 1,
    this.into = 'zh-Hans',
    this.second = '',
    this.words = const [],
    this.off = false,
    this.service = '',
    this.lang = 'en',
    this.keyboard = 0,
    this.atOnce = true,
    this.ask = false,
    this.inBook = false,
  });

  final double keyboard;

  final bool atOnce, ask, inBook;

  final String service, lang;

  final bool off;

  final List<String> words;

  final String into, second;

  final String name, text, sentence;
  final int line, theme;
  final String side, dictionary, translator, action;
  final Size size;
  final double scale;

  EdgeInsets get safe => size.width > size.height
      ? const EdgeInsets.only(left: 59, right: 59, bottom: 21)
      : const EdgeInsets.only(top: 59, bottom: 34);
}

const draggedWords = ['carriages', 'stages', 'wagons', 'barouches'];

const _translations = {
  coachesSentence: '四轮大马车沿着通往客栈的路颠簸而行。',
  'The cyclers raced past the inn before dawn.': '骑车的人在黎明前飞驰经过客栈。',
  plane: '飞机晚了一个小时起飞。',
  perceivedSentence: '她注意到他的声音有了变化。',
  passage: '四轮大马车沿着通往客栈的路颠簸而行。到中午时，他们已经到了河边。',
  'He said xyzzy and nothing happened.': '他说了 xyzzy，什么也没发生。',
  'coaches': '教练',
  'cyclers': '骑自行车的人',
  'aware': '意识到的',
};

const _googleWords = {
  'coaches': [
    {
      'pos': 'noun',
      'base_form': 'coach',
      'entry': [
        {
          'word': '教练',
          'reverse_translation': ['coach', 'trainer', 'instructor'],
        },
        {
          'word': '长途汽车',
          'reverse_translation': ['coach', 'bus'],
        },
        {
          'word': '马车',
          'reverse_translation': ['carriage', 'coach', 'wagon'],
        },
        {
          'word': '车厢',
          'reverse_translation': ['carriage', 'coach', 'car'],
        },
      ],
    },
    {
      'pos': 'verb',
      'entry': [
        {
          'word': '执教',
          'reverse_translation': ['coach'],
        },
        {
          'word': '辅导',
          'reverse_translation': ['tutor', 'coach', 'counsel'],
        },
      ],
    },
  ],
};

final _youdao = {
  'coaches': coaches,
  for (final word in [...draggedWords, 'chariots']) word: coaches,
  'cyclers': cyclers,
  'took': {
    'ec': ec(['v. 拿，取；带走（take 的过去式）'], lemma: 'take', uk: 'tʊk'),
  },
  'took off': tookOff,
  'perceived': perceived,
  'barreled': barreled,
  '投靠': touKao,
  '依靠': {
    'newhh': {
      'dataList': [
        {
          'pinyin': 'yīkào',
          'sense': [
            {
              'def': ['指望别的人或事物来达到目的'],
            },
          ],
        },
      ],
    },
  },
  '东厂': const <String, Object>{},
  '青云寺': {
    'baike': {
      'summarys': [
        {'key': '青云寺', 'summary': '青云寺是山中的一座古寺，始建于唐代，历代多次重修。'},
      ],
    },
  },
  '老亲戚家族': const <String, Object>{},
  'accomodate': {
    'typos': {
      'typo': [
        {'word': 'accommodate'},
        {'word': 'accommodated'},
      ],
    },
  },
};

const _missing = {
  'www.ldoceonline.com/dictionary/perceived',
  'www.ldoceonline.com/dictionary/perceive',
  'www.ldoceonline.com/dictionary/perceiv',
  'www.ldoceonline.com/dictionary/accomodate',
  'dictionary.cambridge.org/dictionary/english/accomodate',
  'dictionary.cambridge.org/dictionary/english-chinese-simplified/accomodate',
  'www.vocabulary.com/dictionary/accomodate',
};
const _refused = {'www.ldoceonline.com/dictionary/barreled'};

const _pages = {
  'www.vocabulary.com/dictionary/perceived': 'vocabulary-perceive.html',
  'cn.bing.com/dict/search': 'bing-perceive.html',
  'dictionary.cambridge.org/dictionary/english/coach': 'cambridge-coaches.html',
  'dictionary.cambridge.org/dictionary/english-chinese-simplified/perceive':
      'cambridge-zh-perceive.html',
  'www.ldoceonline.com/dictionary/coach': 'longman-coach.html',
};

const _redirects = {
  'dictionary.cambridge.org/dictionary/english/coaches':
      '/dictionary/english/coach?q=coaches',
  'dictionary.cambridge.org/dictionary/english-chinese-simplified/perceived':
      '/dictionary/english-chinese-simplified/perceive?q=perceived',
  'www.ldoceonline.com/dictionary/coaches':
      '/spellcheck/english/?q=coaches&entrySet=C',
  'www.ldoceonline.com/dictionary/coache':
      '/spellcheck/english/?q=coache&entrySet=C',
};

const _apple = {
  'perceived': [
    {
      'name': 'English',
      'runs': [
        {'t': 'perceive', 'b': true, 's': 1.3},
        {'t': ' | pəˈsiːv |\n'},
        {'t': 'verb', 'i': true},
        {'t': '\n1 ', 'b': true},
        {'t': 'notice or become aware of something: '},
        {'t': 'she perceived a faint light ahead', 'i': true},
        {'t': '\n2 ', 'b': true},
        {'t': 'think of someone or something in a particular way: '},
        {'t': 'he was perceived as a threat', 'i': true},
      ],
    },
    {
      'name': 'Thesaurus',
      'runs': [
        {'t': 'perceive', 'b': true},
        {'t': '\nnotice, observe, discern, detect, recognize, sense'},
      ],
    },
  ],
};

class _Words extends VocabularyRepository {
  final saved = <VocabularyWord>[];

  VocabularyWord? found;

  @override
  VocabularyWord? find(String word, String sentence) =>
      found ??
      saved.where((w) => w.word == word && w.sentence == sentence).firstOrNull;
  @override
  VocabularyWord? newest(String word) => word == 'take'
      ? VocabularyWord(
          word: 'take',
          note: 'Also: to need time.',
          sentence: 'It will take a day.',
          bookTitle: 'Emma',
        )
      : null;
  @override
  Future<void> save(VocabularyWord word) async {
    if (!saved.contains(word)) saved.add(word);
  }

  @override
  Future<void> delete(List<VocabularyWord> words) async =>
      saved.removeWhere(words.contains);

  @override
  Future<void> restore(VocabularyWord word) => save(word);
}

class _Options extends BookReaderOptionsNotifier {
  _Options(this.shot);
  final Shot shot;

  @override
  BookReaderOptions build() => BookReaderOptions()
    ..translateTo = shot.into
    ..lookupSide = shot.side
    ..translateSecond = shot.second
    ..dictionaryOrder = {
      'en': [shot.dictionary],
    }
    ..dictionariesOff = [
      if (shot.off)
        for (final id in dictionaryGroups['en']!) 'en:$id',
    ]
    ..translator = shot.translator
    ..askService = shot.service
    ..askAtOnce = shot.atOnce
    ..askInBook = shot.inBook;

  @override
  void set(void Function(BookReaderOptions o) change) {
    final next = state.copy();
    change(next);
    state = next;
  }
}

FutureOr<http.Response> cannedAnswer(http.Request r) {
  final u = r.url;
  const json = {'content-type': 'application/json; charset=utf-8'};
  final q = u.queryParameters['q'] ?? '';
  if (u.path.endsWith('/chat/completions')) return _answer(r);
  if (u.host == 'dict.youdao.com') {
    final answer = _youdao[q];
    if (answer == null) return http.Response('', 500);
    return http.Response(jsonEncode(answer), 200, headers: json);
  }
  if (u.host.contains('googleapis')) {
    if (q.startsWith(unansweredWord) && !answering) {
      return Completer<http.Response>().future;
    }
    return http.Response(
      jsonEncode({
        'sentences': [
          {'trans': _translations[q] ?? '[$q]', 'orig': q},
        ],
        'src': 'en',
        'dict': ?_googleWords[q],
      }),
      200,
      headers: json,
    );
  }
  if (u.host == 'api-free.deepl.com') {
    deeplAsked++;
    return http.Response(
      jsonEncode({
        'translations': [
          {'detected_source_language': 'EN', 'text': '长途大巴'},
        ],
      }),
      200,
      headers: json,
    );
  }
  if (u.host == 'www.moedict.tw') {
    return Uri.decodeFull(u.path) == '/a/東廠.json'
        ? http.Response(jsonEncode(dongChang), 200, headers: json)
        : http.Response('', 404);
  }
  if (u.host == 'en.wiktionary.org') return http.Response('', 404);
  if (_missing.contains('${u.host}${u.path}')) return http.Response('', 404);
  if (_refused.contains('${u.host}${u.path}')) return http.Response('', 403);
  if (u.host == 'cn.bing.com' && !q.startsWith('perceive')) {
    return http.Response('', 404);
  }
  if (_redirects['${u.host}${u.path}'] case final to?) {
    return http.Response('', 302, headers: {'location': to}, isRedirect: true);
  }
  final page = _pages['${u.host}${u.path}'];
  return http.Response.bytes(
    page == null
        ? utf8.encode('<html><body></body></html>')
        : File('test/modules/novel_reader/fixtures/$page').readAsBytesSync(),
    200,
    headers: {'content-type': 'text/html; charset=utf-8'},
  );
}

var deviceModel = 'available';

var deeplAsked = 0;

final asked = <Map<String, Object?>>[];

String? reply;

String? refusal;

const _meaningAnswer =
    'Here **took off** means the plane *left the ground*.\n\n'
    '- It is the usual verb for aircraft.\n'
    '- The hour late is measured from the timetable.';

FutureOr<http.Response> _answer(http.Request r) {
  final body = jsonDecode(r.body) as Map<String, Object?>;
  asked.add(body);
  if (refusal case final said?) {
    return http.Response(
      jsonEncode({
        'error': {'message': said},
      }),
      429,
    );
  }
  switch (r.url.host) {
    case 'api.z.ai':
      return Completer<http.Response>().future;
    case 'api.deepseek.com':
      return http.Response(
        '{"error":{"message":"Rate limit reached"}}',
        429,
        headers: {'retry-after': '42'},
      );
    case 'api.openai.com':
      return http.Response('{"error":{"message":"Incorrect API key"}}', 401);
  }
  final turns = (body['messages'] as List).length ~/ 2;
  final answer = reply != null
      ? reply!
      : turns == 1
      ? _meaningAnswer
      : 'Answer $turns: the past of **take off** is **took off**.';
  return http.Response.bytes(
    utf8.encode(
      'data: ${jsonEncode({
        'choices': [
          {
            'delta': {'content': answer},
            'finish_reason': 'stop',
          },
        ],
      })}\n\ndata: [DONE]\n\n',
    ),
    200,
    headers: {'content-type': 'text/event-stream'},
  );
}

Future<Object?> answerAsIphone(MethodCall call) async => switch (call.method) {
  'canDefine' || 'hasDefinition' => true,
  'askAvailability' => deviceModel,
  'definitions' => _apple[call.arguments] ?? const <Object>[],
  'translate' => {'status': 'download', 'source': 'en'},
  'script' => switch (call.arguments) {
    {'text': final String text, 'to': 'Hant'} => text.replaceAll('东厂', '東廠'),
    {'text': final String text} => text.replaceAll('東廠', '东厂'),
    _ => null,
  },
  'wordAt' => switch (call.arguments) {
    {'text': final String text, 'at': final int at}
        when '依靠'.contains(text[at]) =>
      '依靠',
    _ => null,
  },
  'explain' =>
    (call.arguments as Map)['word'] == 'coaches' ? '这里指旧时载客的四轮马车，不是教练。' : null,
  _ => null,
};

const _fontSize = 19.0, _lineHeight = 1.55;
const _line = _fontSize * _lineHeight;

({double top, double bottom}) _wordAt(Shot s) {
  final top = s.safe.top + 30 + s.line * _line;
  return (top: top, bottom: top + _line);
}

Widget _page(BookTheme t, Shot s) {
  final style = TextStyle(
    color: t.fg,
    fontFamily: 'Serif',
    fontSize: _fontSize,
    height: _lineHeight,
    fontFamilyFallback: const ['CJK', 'Symbols'],
  );
  final at = s.sentence.indexOf(s.text);
  const filler =
      'Mr. Pickwick had been up since dawn, and the morning was one of '
      'those that make a man glad to be out of doors. ';
  return ColoredBox(
    color: t.bg,
    child: ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        24 + s.safe.left,
        s.safe.top + 30,
        24 + s.safe.right,
        0,
      ),
      children: [
        if (s.line > 0)
          Text(
            filler * 12,
            style: style,
            maxLines: s.line,
            overflow: TextOverflow.clip,
          ),
        Text.rich(
          TextSpan(
            style: style,
            children: [
              TextSpan(text: s.sentence.substring(0, at)),
              TextSpan(
                text: s.text,
                style: style.copyWith(
                  backgroundColor: t.link.withValues(alpha: 0.25),
                ),
              ),
              TextSpan(
                text:
                    '${s.sentence.substring(at + s.text.length)} '
                    '${filler * 8}',
              ),
            ],
          ),
          overflow: TextOverflow.clip,
        ),
      ],
    ),
  );
}

Widget cardFrame(Shot s, Key key, {VoidCallback? onClose}) {
  final word = _wordAt(s);
  final lookup = BookLookup.fromPage(
    {
      'text': s.text,
      'lang': s.lang,
      'context': s.sentence,
      'paragraph': 'Night had fallen. ${s.sentence}',
      'words': s.words,
      'lower': (word.top + word.bottom) / 2 > s.size.height / 2,
      if (s.ask) 'ask': true,
      'top': word.top,
      'bottom': word.bottom,
    },
    manga: Manga(
      source: 'local',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: '',
      lang: 'en',
      link: '',
      name: 'The Pickwick Papers',
      status: Status.completed,
      description: '',
      sourceId: null,
    ),
    row: Chapter(mangaId: 1, name: 'Chapter 1'),
  );
  final theme = bookThemes[s.theme];
  return RepaintBoundary(
    key: key,
    child: SizedBox.fromSize(
      size: s.size,
      child: ClipRect(
        child: MediaQuery(
          data: MediaQueryData(
            size: s.size,
            padding: s.safe,
            viewPadding: s.safe,
            viewInsets: EdgeInsets.only(bottom: s.keyboard),
            devicePixelRatio: 3,
            textScaler: TextScaler.linear(s.scale),
          ),
          child: ProviderScope(
            overrides: [
              bookReaderOptionsProvider.overrideWith(() => _Options(s)),
            ],
            child: Navigator(
              onDidRemovePage: (_) {},
              pages: [
                MaterialPage<void>(
                  child: Stack(
                    children: [
                      Positioned.fill(child: _page(theme, s)),
                      BookLookupCard(
                        lookup: lookup,
                        colors: theme,
                        onClose: onClose ?? () {},
                        onFind: (_) {},
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

final words = _Words();

const unansweredWord = 'qqnone';
var answering = false;

Future<void> advance(WidgetTester tester, {int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Pages are read in real time, timeouts count on the test clock
Future<void> runOut(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await advance(tester, times: 1);
    await tester.pump(const Duration(seconds: 15));
  }
}

/// Force iOS, Linux on GitHub CI has no voice
List<String> voiceCalls(WidgetTester tester) {
  debugPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugPlatformOverride = null);
  const channel = MethodChannel('flutter_tts');
  final messenger = tester.binding.defaultBinaryMessenger;
  final calls = <String>[];
  messenger.setMockMethodCallHandler(channel, (call) async {
    calls.add(call.method);
    return call.method == 'speak' ? 1 : null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return calls;
}

void useCards() {
  final folder = Directory.systemTemp.createTempSync('lookup');
  setUpAll(() => _setUpCards(folder.path));
  tearDownAll(() => folder.deleteSync(recursive: true));
}

Future<void> _setUpCards(String folder) async {
  vocabularyRepository = words;
  FlutterSecureStorage.setMockInitialValues({
    for (final id in ['groq', 'zai', 'deepseek', 'openai'])
      LookupKeys.ask(id): 'key',
  });
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => folder,
      );
  // Load now, a future cached on one test's clock hangs in the next
  await OfflineDictionaryFiles.english.dictionary;
  await OfflineDictionaryFiles.chinese.dictionary;
  if (!live) {
    http.runWithClient(
      () => lookupClient,
      () => MockClient((r) async => cannedAnswer(r)),
    );
  }
  await loadShotFonts();
}
