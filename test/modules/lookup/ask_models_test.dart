import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/lookup/ask_conversation.dart';
import 'package:mangayomi/modules/lookup/ask_models.dart';
import 'package:mangayomi/modules/lookup/ask_services.dart';
import 'package:mangayomi/modules/lookup/model_ratings.dart';

import '../../support/pump_until.dart';
import 'endless_server.dart';

late HttpServer server;

final answers = <String, Object>{};
final asked = <String>[];
final bodies = <String>[];
final keys = <String?>{};

Future<void>? hold;

class _At extends AiConfig {
  _At(super.service, this.path, {super.model, super.key = 'k', this.port});
  final String path;
  final int? port;

  @override
  String get url => 'http://127.0.0.1:${port ?? server.port}$path';

  @override
  AiConfig withModel(String model) =>
      _At(service, path, model: model, key: key, port: port);
}

AiConfig at(
  String id, {
  String path = '/v1',
  String model = '',
  String key = 'k',
  int? port,
}) => _At(aiService(id)!, path, model: model, key: key, port: port);

AiConfig openRouter({String key = 'k'}) =>
    at('openrouter', path: '/openrouter.ai/api/v1', key: key);

Map<String, Object?> listed(List<Object?> models) => {'data': models};

Future<List<String>> models(AiConfig c) async => [
  for (final m in (await aiModels(c)).models) m.id,
];

void _holdServer() {
  final held = Completer<void>();
  hold = held.future;
  addTearDown(() {
    held.complete();
    hold = null;
  });
}

void main() {
  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final body = await utf8.decodeStream(r);
      final model = body.isEmpty ? '' : (jsonDecode(body) as Map)['model'];
      asked.add('${r.uri.path}${model == '' ? '' : ' $model'}');
      bodies.add(body);
      keys.add(
        r.headers.value('x-goog-api-key') ?? r.headers.value('authorization'),
      );
      await hold;
      final answer = answers[model] ?? answers[r.uri.path] ?? 404;
      if (answer is (int, String)) {
        r.response
          ..statusCode = answer.$1
          ..write(
            jsonEncode({
              'error': {'message': answer.$2},
            }),
          );
      } else if (answer is int) {
        r.response.statusCode = answer;
      } else {
        r.response.write(jsonEncode(answer));
      }
      await r.response.close();
    });
  });
  setUp(() {
    answers.clear();
    asked.clear();
    bodies.clear();
    keys.clear();
  });
  tearDownAll(() => server.close(force: true));

  test("Gemini's own list is asked, for the models that write text", () async {
    Map<String, Object?> model(
      String name, [
      String does = 'generateContent',
    ]) => {
      'name': 'models/$name',
      'supportedGenerationMethods': [does, 'countTokens'],
    };
    answers['/v1beta/models'] = {
      'models': [
        model('gemini-3.8-flash'),
        model('gemini-3.5-flash-lite'),
        model('gemini-3.8-flash-001'),
        model('gemma-4-31b-it'),
        for (final other in const [
          'gemini-nano-banana-3',
          'nano-banana-pro-preview',
          'gemini-3.1-flash-image',
          'gemini-3.8-flash-tts',
          'gemini-4-live',
          'gemini-transcribe-1',
          'gemini-omni-1.2-flash',
          'gemini-decision-2',
          'gemini-robotics-er-2-preview',
          'deep-research-preview-04-2026',
          'antigravity-preview-09-2026',
          'lyria-4',
          'genie-4',
        ])
          model(other),
        model('gemini-embedding-2', 'embedContent'),
        model('veo-4', 'predictLongRunning'),
        model('aqa', 'generateAnswer'),
      ],
    };
    expect(await models(at('gemini', path: '/v1beta/openai')), [
      'gemini-3.5-flash-lite',
      'gemini-3.8-flash',
      'gemma-4-31b-it',
    ]);
    expect(asked, ['/v1beta/models']);
    expect(keys, {'k'});
  });

  test(
    'each service lists what answers, by its names and its fields',
    () async {
      answers['/v1/models'] = listed([
        for (final id in const [
          'gpt-6-luna',
          'gpt-6.1-terra',
          'gpt-5.4',
          'gpt-5.4-2026-03-05',
          'o3-2026-01-02',
          'gpt-image-2.6-flare',
          'gpt-live-1.2',
          'gpt-realtime-2.1-mini',
          'gpt-audio-1.5',
          'gpt-transcribe',
          'gpt-4o-mini-tts',
          'tts-1-hd',
          'whisper-1',
          'text-embedding-3-small',
          'omni-moderation-latest',
          'gpt-3.5-turbo-instruct',
          'davinci-002',
          'sora-2',
        ])
          {'id': id},
        {'id': 'llama-3.3-70b-versatile', 'active': true},
        {'id': 'qwen/qwen3-32b', 'active': false},
        {'id': 'meta-llama/llama-prompt-guard-2-22m', 'active': true},
        {'id': 'openai/gpt-oss-safeguard-20b', 'active': true},
        {'id': 'canopylabs/orpheus-v1-english', 'active': true},
        {'id': 'glm-4.6v-flash'},
        {'id': 'cogview-4'},
        {'id': 'cogvideox-3'},
        {'id': 'glm-ocr'},
        {'id': 'glm-asr-2512'},
        {
          'id': 'Mistral-Small-3.2-24B-Instruct-2506',
          'max_completion_tokens': 1,
        },
        {'id': 'solaria-3', 'max_completion_tokens': 0},
        {'id': 'bge-m3', 'max_completion_tokens': 0},
        {'id': 'nvr-tts-en-us', 'max_completion_tokens': 0},
        {'id': 'stable-diffusion-xl-base-v10', 'max_completion_tokens': 0},
        {'id': 'nomic-embed-text:latest'},
        {'id': 'gemma3:4b'},
        {'id': 'bge-large'},
      ]);
      expect(await models(at('openai')), [
        'gpt-6-luna',
        'gemma3:4b',
        'glm-4.6v-flash',
        'gpt-5.4',
        'gpt-6.1-terra',
        'llama-3.3-70b-versatile',
        'Mistral-Small-3.2-24B-Instruct-2506',
        'o3-2026-01-02',
      ]);
    },
  );

  Map<String, Object?> routed(
    String id,
    String price, {
    List<String> gives = const ['text'],
    String at = '/api/v1/chat/completions',
  }) => {
    'id': id,
    'architecture': {'output_modalities': gives},
    'pricing': {'prompt': price, 'completion': price},
    'endpoints': [at],
  };
  final routes = listed([
    routed('openai/gpt-6-luna', '0.000001'),
    routed('google/gemma-4-31b-it:free', '0'),
    routed('z-ai/glm-5.3:free', '0'),
    routed('openrouter/auto', '-1'),
    routed('google/gemini-nano-banana-3', '0.1', gives: ['image', 'text']),
    routed('openai/gpt-6-luna:batch', '0.0000005', at: '/api/v1/batches'),
  ]);

  test('an account that never paid has the free ones alone, unasked', () async {
    answers['/openrouter.ai/api/v1/models'] = routes;
    answers['/openrouter.ai/api/v1/key'] = {
      'data': {'is_free_tier': true},
    };
    final offer = await aiModels(openRouter());
    expect(
      [for (final m in offer.models) (m.id, m.free)],
      [
        ('google/gemma-4-31b-it:free', true),
        ('z-ai/glm-5.3:free', true),
        ('openai/gpt-6-luna', false),
        ('openrouter/auto', false),
      ],
    );
    expect(offer.uses(const {}), {
      'openai/gpt-6-luna': ModelUse.credit,
      'openrouter/auto': ModelUse.credit,
    });
    expect(
      asked,
      unorderedEquals([
        '/openrouter.ai/api/v1/models',
        '/openrouter.ai/api/v1/key',
      ]),
    );
    answers['/openrouter.ai/api/v1/key'] = 500;
    expect((await aiModels(openRouter())).uses(const {}), isEmpty);
  });

  test('what was learned holds for its key, and credit for all that cost', () {
    final service = aiService('openai')!;
    AiConfig c(String model, {String key = 'one'}) =>
        AiConfig(service, model: model, key: key);
    AiOffer offer([String key = 'one']) =>
        AiOffer(c('', key: key), const [AiModel('a'), AiModel('b')]);

    TriedModels known = const {};
    void ask(AiConfig asked, [String? failure, int? ms]) => known =
        tried(
          known,
          asked,
          failure == null ? null : AiFailure(failure),
          took: ms == null ? null : Duration(milliseconds: ms),
          now: DateTime(2026, 12, 24),
        ) ??
        known;

    ask(c('a'), 'credit');
    expect(offer().uses(known), {'a': ModelUse.credit, 'b': ModelUse.credit});
    expect(offer('two').uses(known), isEmpty);
    ask(c('b'));
    expect(offer().uses(known), {'b': ModelUse.works});
    ask(c('a'), 'access');
    ask(c('a'), 'limit');
    ask(c('b'), 'network');
    expect(offer().uses(known), {'a': ModelUse.access, 'b': ModelUse.works});
    ask(c('b'), null, 2400);
    ask(c('b'), 'limit', 100);
    expect(offer().seen(known)['b']!.seconds, 2.4);
    ask(c('b'), 'blocked', 100);
    expect(offer().seen(known)['b']!.seconds, 2.4);
    ask(c('b'), 'timeout', 60000);
    expect(offer().seen(known)['b'], (
      use: ModelUse.slow,
      seconds: 60.0,
      at: DateTime(2026, 12, 24),
    ));
    ask(c('b'), null, 900);
    expect(offer().seen(known)['b']!.use, ModelUse.works);
    ask(c('a', key: 'two'));
    expect(offer('two').uses(known), {'a': ModelUse.works});
    expect(offer().uses(known), isEmpty);
    expect('$known', isNot(contains('two')));
  });

  test('where some are free, one that needs credit says nothing of others', () {
    final c = AiConfig(aiService('gemini')!, model: 'a', key: 'k');
    final known = tried(const {}, c, const AiFailure('plan'))!;
    expect(AiOffer(c, const [AiModel('a'), AiModel('b')]).uses(known), {
      'a': ModelUse.credit,
    });
  });

  final question = askCheckQuestion(language: 'en', long: false);

  Future<Map<String, String?>> check(
    AiConfig c,
    List<String> models, {
    Duration within = const Duration(seconds: 30),
    Future<void>? stop,
    void Function(List<String> models)? leftOut,
  }) async {
    final came = <String, String?>{};
    await tryModels(
      c,
      models,
      question: question,
      within: within,
      stop: stop,
      leftOut: leftOut,
      gone: () => false,
      tell: (asked, failure, took) => came[asked.model] = failure?.kind,
    );
    return came;
  }

  const fine = {
    'choices': [
      {
        'message': {'content': 'OK'},
        'finish_reason': 'stop',
      },
    ],
  };

  test('a check asks each model once and tells them apart', () async {
    answers.addAll({
      'works': fine,
      'paid': (429, 'Quota exceeded for metric: free_tier_requests, limit: 0'),
      'closed': (403, 'Project `p` does not have access to model `closed`'),
      'gone': (404, 'The model `gone` does not exist'),
      'draws': (400, 'This model only makes pictures'),
      'busy': (429, 'Rate limit reached'),
    });
    expect(
      await check(at('zai'), ['works', 'paid', 'closed', 'gone', 'busy']),
      {
        'works': null,
        'paid': 'plan',
        'closed': 'access',
        'gone': 'model',
        'busy': 'limit',
      },
    );
    expect(asked, hasLength(5));
    expect(await check(at('zai'), ['draws']), {'draws': 'model'});
  });

  test('a check stops where the others would fail alike', () async {
    final many = [for (var i = 0; i < 40; i++) 'm$i'];
    for (final (service, status, said) in const [
      ('gemini', 400, 'API key not valid. Please pass a valid API key.'),
      ('openai', 429, 'You exceeded your current quota: insufficient_quota'),
    ]) {
      asked.clear();
      answers['/v1/chat/completions'] = (status, said);
      final without = <String>[];
      final came = await check(at(service), many, leftOut: without.addAll);
      expect(asked.length, lessThanOrEqualTo(8), reason: service);
      expect({...came.keys, ...without}, {...many}, reason: service);
    }
  });

  test('a check asks what the card asks, and an answer cut at its length is '
      'one that works', () async {
    answers['cut'] = {
      'choices': [
        {
          'message': {'content': 'It means'},
          'finish_reason': 'length',
        },
      ],
    };
    expect(await check(at('zai'), ['cut']), {'cut': null});
    final messages = (jsonDecode(bodies.single) as Map)['messages'] as List;
    expect(messages.first['content'], startsWith('You help someone reading'));
    expect(
      messages.last['content'],
      allOf(
        contains(
          'The sentence: After three days of rain the old bridge ⟦gave way⟧.',
        ),
        contains('in exactly this sentence?'),
      ),
    );
  });

  test('a service without a key is left alone at its first limit', () async {
    answers['/v1/chat/completions'] = (429, 'Rate limit reached');
    expect(await check(at('ovh', key: ''), ['a', 'b', 'c']), {'a': 'limit'});
    expect(asked, hasLength(1));
  });

  test('a model without its whole answer in time is given up', () async {
    _holdServer();
    final time = Stopwatch()..start();
    final came = await check(at('zai'), [
      'a',
      'b',
    ], within: const Duration(milliseconds: 80));
    expect(came, {'a': 'timeout', 'b': 'timeout'});
    expect(time.elapsedMilliseconds, inInclusiveRange(80, 5000));
  });

  test('a stopped check ends what it was asking', () async {
    final endless = await EndlessServer.start('');
    final stop = Completer<void>();
    final came = check(at('zai', port: endless.port), [
      'a',
      'b',
    ], stop: stop.future);
    await waitUntil(() => endless.gone.length == 2, what: 'both to be asked');
    stop.complete();
    expect(await came, {'a': 'stopped', 'b': 'stopped'});
    await Future.wait(endless.gone);
  });

  test('a known effort is not asked in vain', () {
    addTearDown(() => modelRatings = ModelRatings());
    Map<String, Object?> body(String model) => aiRequestFor(
      AiConfig(aiService('gemini')!, model: model, key: 'k'),
      const [],
    ).body;
    modelRatings = ModelRatings([
      {
        'id': 'google/gemini-3.8-flash',
        'reasoning': {
          'supported_efforts': ['high', 'medium'],
        },
      },
    ]);
    expect(body('gemini-3.8-flash'), isNot(contains('reasoning_effort')));
    expect(body('gemini-3.5-flash-lite')['reasoning_effort'], 'low');
  });

  Map<String, Object?> routerModel(
    String id,
    int created,
    String price, [
    String? slug,
  ]) => {
    'id': id,
    'canonical_slug': slug ?? id,
    'created': created,
    'pricing': {'completion': price, 'prompt': '0'},
    'description': 'left out',
  };

  final listedByRouter = {
    'data': [
      routerModel('anthropic/claude-opus-5.6', 1797877359, '0.00002'),
      routerModel('anthropic/claude-opus-5.5', 1791397883, '0.00002'),
      routerModel('google/gemini-helium', 1797612338, '0.0000075'),
      routerModel('~google/gemini-helium-latest', 1797612338, '0.0000075'),
      routerModel('google/gemini-4-hydrogen', 1794506460, '0.0000075'),
      routerModel('anthropic/claude-haiku-5.5', 1791397883, '0.0000005'),
      routerModel(
        'openai/gpt-6-luna',
        1790100786,
        '0.0000005',
        'openai/gpt-6-luna-20260922',
      ),
      routerModel('google/gemini-3.8-flash', 1788362056, '0.000004125'),
      routerModel('google/gemma-4-31b-it', 1775148411, '0.00000035'),
      routerModel('google/gemma-4-31b-it:free', 1775148411, '0'),
      routerModel('qwen/qwen3.8-27b', 1786722910, '0.00000196'),
      routerModel('meta-llama/llama-3.1-8b-instruct', 1721692800, '0.00000003'),
      routerModel('liquid/lfm-3-1.7b', 1797000000, '0.0000002'),
      routerModel('a/free-only', 1797000000, '0'),
    ],
  };

  Map<String, Object?> voted(String name, num rating, [num votes = 100]) => {
    'row': {
      'model_name': name,
      'rating': rating,
      'vote_count': votes,
      'organization': 'left out',
    },
  };

  final votedOnArena = {
    'num_rows_total': 13,
    'rows': [
      voted('Claude Opus 5.5 (High)', 1502.7),
      voted('Gemini 3.8 Flash (High)', 1497.7),
      voted('Gemini Helium (xHigh)', 1496.5),
      voted('Gemini 4 Hydrogen (xHigh)', 1495.3),
      voted('GPT-6 Luna', 1450.1),
      voted('Gemma 4 31B', 1449.2),
      voted('Qwen3.8-27B (No Thinking)', 1380, 20),
      voted('Qwen3.8-27B', 1440.4, 300),
      voted('Claude Haiku 5.5 (20261007)', 1433.8),
      voted('Granite 4.2 3B', 1300.9),
      voted('Meta-Llama-3.1-8B-Instruct', 1212.6),
      voted('GPT-4o (2024-05-13)', 1345),
      {
        'row': {'model_name': 'without votes'},
      },
    ],
  };

  ModelRatings rated() => ModelRatings(
    modelRatingsExtract(listedByRouter),
    modelVotesExtract(votedOnArena),
  );

  test('how good a model is: the votes on it, else its age and price', () {
    final kept = modelRatingsExtract(listedByRouter);
    expect(kept.first, isNot(contains('description')));
    expect(modelVotesExtract(votedOnArena).first, [
      'Claude Opus 5.5 (High)',
      1503,
      100,
    ]);
    final ratings = rated();
    expect(ratings.rate('gemini-3.8-flash'), (score: 82, estimated: false));
    expect(ratings.rate('llama-3.1-8b-instant'), (score: 0, estimated: false));
    final newest = ratings.rate('claude-opus-5-6')!;
    expect(newest.estimated, isTrue);
    expect(newest.score, greaterThan(ratings.rate('gpt-6-luna')!.score));
    expect(ratings.rate('liquid/lfm-3-1.7b'), (score: 9, estimated: true));
    expect(ratings.rate('free-only'), isNull);
    expect(ModelRatings(kept).rate('gemini-3.8-flash'), isNull);
  });

  test('a model is known by every service\'s name for it, or not at all', () {
    final ratings = rated();
    int? score(String name) => ratings.rate(name)?.score;
    for (final (name, same) in const [
      ('claude-haiku-5-5', 'anthropic/claude-haiku-5.5'),
      ('claude-haiku-5-5-20261007', 'anthropic/claude-haiku-5.5'),
      ('gpt-6-luna-2026-09-22', 'openai/gpt-6-luna'),
      ('google/gemma-4-31b-it:free', 'google/gemma-4-31b-it'),
      ('gemini-3.8-flash-001', 'google/gemini-3.8-flash'),
      ('Qwen3.8-27B', 'qwen/qwen3.8-27b'),
      ('gpt-4o-2024-08-06', 'openai/gpt-4o'),
    ]) {
      expect(score(name), isNotNull, reason: name);
      expect(score(name), score(same), reason: name);
    }
    expect(score('qwen3.8-27b'), greaterThan(score('claude-haiku-5-5')!));
    for (final name in const [
      'gemma4:31b',
      'gemini-3.8-flash-live',
      'gemini-3.8',
      'claude-haiku-5',
    ]) {
      expect(score(name), isNull, reason: name);
    }
  });

  test('the best, the fastest and the smartest sort what is known', () {
    const known = <String, (int?, double?)>{
      'quick': (20, 1.0),
      'good': (60, 30.0),
      'fair': (50, 3.0),
      'unscored': (null, 0.5),
      'untimed': (65, null),
      'new': (null, null),
    };
    List<String> by(AskSort sort) => sortModels(
      known.keys,
      sort,
      score: (m) => known[m]!.$1,
      seconds: (m) => known[m]!.$2,
    );
    expect(by(AskSort.both), [
      'fair',
      'quick',
      'good',
      'untimed',
      'unscored',
      'new',
    ]);
    expect(by(AskSort.fast), [
      'unscored',
      'quick',
      'fair',
      'good',
      'untimed',
      'new',
    ]);
    expect(by(AskSort.smart), [
      'untimed',
      'good',
      'fair',
      'quick',
      'unscored',
      'new',
    ]);
  });
}
