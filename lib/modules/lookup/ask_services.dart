import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:mangayomi/modules/lookup/lookup_http.dart';
import 'package:mangayomi/modules/lookup/model_ratings.dart';

const deviceService = 'device';

enum AiGroup { free, keyless, paid, own }

class AiService {
  const AiService(
    this.id,
    this.group, {
    this.name = '',
    this.url = '',
    this.model = '',
    this.keyPage = '',
    this.extras = const {},
    this.countsAhead = false,
  });

  final String id;
  final AiGroup group;

  final String name;

  final String url, model;

  final String keyPage;

  final Map<String, Object?> extras;

  final bool countsAhead;

  bool get anthropic => id == 'anthropic';
  bool get takesKey => group != AiGroup.keyless;
  bool get needsKey => group == AiGroup.free || group == AiGroup.paid;
  bool get ownAddress => group == AiGroup.own;
}

const aiServices = [
  AiService(
    'gemini',
    AiGroup.free,
    name: 'Google Gemini',
    url: 'https://generativelanguage.googleapis.com/v1beta/openai',
    model: 'gemini-3.5-flash-lite',
    keyPage: 'https://aistudio.google.com/apikey',
    extras: {'reasoning_effort': 'low'},
  ),
  AiService(
    'groq',
    AiGroup.free,
    name: 'Groq',
    url: 'https://api.groq.com/openai/v1',
    model: 'openai/gpt-oss-120b',
    keyPage: 'https://console.groq.com/keys',
    extras: {'include_reasoning': false, 'reasoning_effort': 'low'},
    countsAhead: true,
  ),
  AiService(
    'openrouter',
    AiGroup.free,
    name: 'OpenRouter',
    url: 'https://openrouter.ai/api/v1',
    model: 'google/gemma-4-31b-it:free',
    keyPage: 'https://openrouter.ai/keys',
  ),
  AiService(
    'ovh',
    AiGroup.keyless,
    name: 'OVHcloud',
    url: 'https://oai.endpoints.kepler.ai.cloud.ovh.net/v1',
    model: 'Qwen3.8-27B',
    extras: {'reasoning_effort': 'none'},
  ),
  AiService(
    'openai',
    AiGroup.paid,
    name: 'OpenAI',
    url: 'https://api.openai.com/v1',
    model: 'gpt-6-luna',
    keyPage: 'https://platform.openai.com/api-keys',
    extras: {'reasoning_effort': 'low'},
  ),
  AiService(
    'anthropic',
    AiGroup.paid,
    name: 'Anthropic',
    url: 'https://api.anthropic.com/v1',
    model: 'claude-haiku-5-5',
    keyPage: 'https://platform.claude.com/settings/keys',
    extras: {
      'thinking': {'type': 'disabled'},
    },
  ),
  AiService(
    'deepseek',
    AiGroup.paid,
    name: 'DeepSeek',
    url: 'https://api.deepseek.com',
    model: 'deepseek-flash',
    keyPage: 'https://platform.deepseek.com/api_keys',
    extras: {
      'thinking': {'type': 'disabled'},
    },
  ),
  AiService(
    'zai',
    AiGroup.paid,
    name: 'Z.ai',
    url: 'https://api.z.ai/api/paas/v4',
    model: 'glm-4.7-flash',
    keyPage: 'https://z.ai/manage-apikey/apikey-list',
    extras: {
      'thinking': {'type': 'disabled'},
    },
  ),
  AiService('computer', AiGroup.own),
  AiService('custom', AiGroup.own),
];

AiService? aiService(String id) =>
    aiServices.where((s) => s.id == id).firstOrNull;

class AiConfig {
  AiConfig(this.service, {String url = '', String model = '', String key = ''})
    : url = service.ownAddress ? _address(service, url) : service.url,
      model = model.trim().isEmpty ? service.model : model.trim(),
      key = service.takesKey ? key.trim() : '';

  final AiService service;
  final String url, model, key;

  AiConfig withModel(String model) =>
      AiConfig(service, url: url, model: model, key: key);

  String get modelName => model.split('/').last;

  bool get ready =>
      url.isNotEmpty &&
      model.isNotEmpty &&
      (!service.needsKey || key.isNotEmpty);
}

String _address(AiService service, String typed) {
  var a = typed.trim();
  if (a.isEmpty) return '';
  final computer = service.id == 'computer';
  if (!a.contains('://')) a = '${computer ? 'http' : 'https'}://$a';
  a = a.replaceAll(RegExp(r'/+$'), '');
  final uri = Uri.tryParse(a);
  return computer && uri != null && uri.path.isEmpty ? '$a/v1' : a;
}

Uri aiEndpoint(String base) {
  final b = base.trim().replaceAll(RegExp(r'/+$'), '');
  return Uri.parse(b.endsWith('/chat/completions') ? b : '$b/chat/completions');
}

typedef AiLimit = ({int count, bool tokens, bool daily});

class AiFailure implements Exception {
  const AiFailure(
    this.kind, {
    this.detail = '',
    this.retryAfter = 0,
    this.daily = false,
    this.limit,
    this.over = 0,
  });

  final String kind;

  final String detail;

  final int retryAfter;

  final bool daily;

  final AiLimit? limit;

  final int over;

  int get minuteWait => kind != 'limit' || daily || retryAfter > 90
      ? 0
      : retryAfter > 0
      ? retryAfter
      : 30;

  @override
  String toString() =>
      'AiFailure($kind${detail.isEmpty ? '' : ', $detail'}'
      '${retryAfter == 0 ? '' : ', ${retryAfter}s'})';
}

Object? _decoded(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

AiFailure aiFailure(
  Object? body, {
  int status = 0,
  Map<String, String> headers = const {},
}) {
  var json = body is String ? _decoded(body) ?? body : body;
  if (json is List && json.isNotEmpty) json = json.first;
  var message = '', code = '';
  if (json is Map) {
    final e = json['error'] is Map ? json['error'] as Map : json;
    message =
        '${e['message'] ?? json['detail'] ?? (json['error'] is String ? json['error'] : '')}';
    code = '${e['code'] ?? ''} ${e['type'] ?? ''} ${e['status'] ?? ''}';
    if (status == 0 && e['code'] is int) status = e['code'] as int;
  } else {
    message = '${json ?? ''}'.trim();
  }
  final said = '$code $message'.toLowerCase();
  bool has(String pattern) => RegExp(pattern).hasMatch(said);
  final kind =
      status == 402 ||
          has(
            'insufficient_quota|insufficient (balance|credit|fund)|credit.balance|billing_error|payment_required',
          )
      ? 'credit'
      // Gemini says "limit: 0" for models with no free use
      : has(r'\blimit: 0(?![.\d])')
      ? 'plan'
      : has(
          'permissions?_error|model_permission|not yet include access|not have (access|permission) to (?!it\\b)|requires terms',
        )
      ? 'access'
      : status == 429 || has('rate.?limit|resource_exhausted|too many requests')
      ? 'limit'
      : status != 401 &&
            has(
              'content_filter|content_policy|content management|safety|moderation|prohibited|sensitive',
            )
      ? 'blocked'
      : status == 401 ||
            status == 403 ||
            has(
              'authentication_error|invalid[ _]api[ _]?key|incorrect api key|valid api key|api[ _-]?key (is )?(not valid|invalid)',
            )
      ? 'key'
      : status == 413 ||
            has(
              'context.?length|context window|maximum context|too long|too many tokens',
            )
      ? 'tooLong'
      : status == 404 ||
            has(
              'model_not_found|not_found_error|no such model|unknown model|not a chat model|model.*(not found|does not exist)',
            )
      ? 'model'
      : status == 408 || status == 504
      ? 'timeout'
      : status >= 500 || has('overloaded')
      ? 'server'
      : 'error';
  final detail = [if (status > 0) 'HTTP $status', message.trim()].join(' ');
  var wait =
      int.tryParse(headers['retry-after'] ?? '') ??
      int.tryParse(headers['ratelimit-reset'] ?? '') ??
      0;
  if (wait == 0 && body is String) {
    final said = RegExp(
      r'"retryDelay":\s*"(?:(\d+)m)?(\d+)|again in (?:(\d+)m)?(\d+)(?:\.\d+)?s\b',
    ).firstMatch(body);
    int part(int i) => int.tryParse(said?[i] ?? said?[i + 2] ?? '') ?? 0;
    if (said != null) wait = 60 * part(1) + part(2);
  }
  final all = '$body';
  final daily =
      kind == 'limit' &&
      RegExp(
        r'per[ _-]?day|daily|\b[io]?[rt]pd\b',
        caseSensitive: false,
      ).hasMatch(all);
  int? number(String pattern) => int.tryParse(
    RegExp(
          '$pattern([0-9][0-9,]*)',
          caseSensitive: false,
        ).firstMatch(all)?[1]?.replaceAll(',', '') ??
        '',
  );
  final count = number(r'\blimit(?: of|:)? ');
  final asked = number(r'\brequested ') ?? 0;
  final of = RegExp(
    r'(token|request)s?(?:[ _]per\b|\b,? limit\b|per[A-Z])',
    caseSensitive: false,
  ).firstMatch(all)?[1]?.toLowerCase();
  return AiFailure(
    kind,
    detail: detail.length > 200 ? detail.substring(0, 200) : detail,
    retryAfter: kind == 'limit' ? wait : 0,
    daily: daily,
    limit: kind == 'limit' && count != null && count > 0 && of != null
        ? (count: count, tokens: of == 'token', daily: daily)
        : null,
    over: kind == 'limit' && count != null && asked > count ? asked - count : 0,
  );
}

AiFailure aiFailureOfError(Object e) => switch (e) {
  AiFailure() => e,
  TimeoutException() => const AiFailure('timeout'),
  SocketException() ||
  TlsException() ||
  HttpException() ||
  http.ClientException() => AiFailure('network', detail: '$e'),
  _ => AiFailure('error', detail: '$e'),
};

String visibleAnswer(String raw) {
  var text = raw.replaceAll(RegExp(r'<think>.*?</think>', dotAll: true), '');
  final open = text.indexOf('<think>');
  if (open >= 0) text = text.substring(0, open);
  // Some models send only the closing think tag
  final close = text.lastIndexOf('</think>');
  if (close >= 0) text = text.substring(close + '</think>'.length);
  text = text.trimLeft();
  return '<think>'.startsWith(text) ? '' : text;
}

String contentText(Object? content) => content is List
    ? content.map((p) => p is Map ? '${p['text'] ?? ''}' : '${p ?? ''}').join()
    : '${content ?? ''}';

Map<String, String> aiHeaders(AiConfig c) {
  if (!goesInHeader(c.key)) throw const AiFailure('key');
  return c.service.anthropic
      ? {'x-api-key': c.key, 'anthropic-version': '2026-10-21'}
      : {if (c.key.isNotEmpty) 'Authorization': 'Bearer ${c.key}'};
}

Map<String, Object?> _extrasFor(AiConfig c) {
  if (c.service.id == 'groq' && !c.model.contains('gpt-oss')) {
    return c.model.contains('qwen')
        ? const {'include_reasoning': false, 'reasoning_effort': 'none'}
        : const {};
  }
  final efforts = modelRatings.efforts(c.model);
  return {
    for (final MapEntry(:key, :value) in c.service.extras.entries)
      if (efforts == null ||
          !(key == 'reasoning_effort' && !efforts.contains(value) ||
              key == 'thinking' && !efforts.contains('none')))
        key: value,
  };
}

final _allowed = <String, int>{};

String _asAllowed(AiConfig c) => '${c.url} ${c.model}';

int _roomFor(AiConfig c, int room) => math.min(
  room + (c.model.contains('gpt-oss') ? 400 : 0),
  _allowed[_asAllowed(c)] ?? 1 << 30,
);

int tokensFor(String text) {
  final wide = _wide.allMatches(text).length;
  return wide * 2 + (text.length - wide) ~/ 2;
}

final _wide = RegExp(r'[^\u0000-\u024f\u2000-\u206f]');

({Uri uri, Map<String, String> headers, Map<String, Object?> body})
aiRequestFor(
  AiConfig c,
  List<Map<String, String>> messages, {
  bool extras = true,
  int room = 0,
}) {
  final system = [
    for (final m in messages)
      if (m['role'] == 'system') m['content'],
  ];
  return (
    uri: c.service.anthropic
        ? Uri.parse('${c.url}/messages')
        : aiEndpoint(c.url),
    headers: {
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream',
      ...aiHeaders(c),
    },
    body: {
      'model': c.model,
      'stream': true,
      if (c.service.anthropic) ...{
        'max_tokens': math.max(1500, math.min(room * 4, 32000)),
        if (system.isNotEmpty) 'system': system.join('\n'),
        'messages': [
          for (final m in messages)
            if (m['role'] != 'system') m,
        ],
      } else
        'messages': messages,
      if (c.service.countsAhead && room > 0)
        'max_completion_tokens': _roomFor(c, room),
      if (extras) ..._extrasFor(c),
    },
  );
}

const aiPatience = Duration(seconds: 60);

Stream<String> askAi(
  AiConfig c,
  List<Map<String, String>> messages, {
  Duration patience = aiPatience,
  int room = 0,
}) {
  final abort = Completer<void>();
  late final StreamController<String> out;
  Timer? timer;
  var timedOut = false, cancelled = false;
  void stop() {
    if (!abort.isCompleted) abort.complete();
  }

  void wait() {
    timer?.cancel();
    timer = Timer(patience, () {
      timedOut = true;
      stop();
    });
  }

  Future<void> run() async {
    try {
      wait();
      await _ask(
        c,
        messages,
        abort.future,
        room: room,
        heard: wait,
        onText: (text) {
          if (!cancelled) out.add(text);
        },
      );
    } catch (e) {
      if (!cancelled) {
        out.addError(
          timedOut ? const AiFailure('timeout') : aiFailureOfError(e),
        );
      }
    } finally {
      timer?.cancel();
      if (!cancelled) unawaited(out.close());
    }
  }

  out = StreamController<String>(
    onListen: () => unawaited(run()),
    onCancel: () {
      cancelled = true;
      timer?.cancel();
      stop();
    },
  );
  return out.stream;
}

Future<http.StreamedResponse> _send(
  AiConfig c,
  List<Map<String, String>> messages,
  Future<void> abort, {
  required bool extras,
  required int room,
}) {
  final r = aiRequestFor(c, messages, extras: extras, room: room);
  final request = http.AbortableRequest('POST', r.uri, abortTrigger: abort)
    // A redirect would send the API key to another address
    ..followRedirects = false
    ..headers.addAll(r.headers)
    ..bodyBytes = utf8.encode(jsonEncode(r.body));
  // abortTrigger does nothing while still connecting
  return Future.any([
    lookupClient.send(request),
    abort.then((_) => throw http.RequestAbortedException(r.uri)),
  ]);
}

Future<void> _ask(
  AiConfig c,
  List<Map<String, String>> messages,
  Future<void> abort, {
  required int room,
  required void Function() heard,
  required void Function(String text) onText,
}) async {
  var extras = _extrasFor(c).isNotEmpty;
  late http.StreamedResponse response;
  for (var tries = 0; ; tries++) {
    response = await _send(c, messages, abort, extras: extras, room: room);
    if (response.statusCode == 200) break;
    final failure = aiFailure(
      await response.stream.bytesToString(),
      status: response.statusCode,
      headers: response.headers,
    );
    if (response.statusCode == 400 && extras) {
      // Some models reject the extra parameters with a 400
      extras = false;
      continue;
    }
    if (!c.service.countsAhead || failure.over == 0 || room == 0) throw failure;
    final had = _roomFor(c, room);
    final less = math.min(had - failure.over, failure.limit?.count ?? had);
    if (less < 100 || tries > 2) throw failure;
    _allowed[_asAllowed(c)] = less * 9 ~/ 10;
  }
  const decoder = Utf8Decoder(allowMalformed: true);
  if (!(response.headers['content-type'] ?? '').contains('event-stream')) {
    final json = _decoded(decoder.convert(await response.stream.toBytes()));
    final event = _readEvent(json);
    if (event.failure case final failure?) throw failure;
    final text = visibleAnswer(event.text);
    if (text.isEmpty) throw const AiFailure('empty');
    onText(text);
    if (_cut(event.end)) throw const AiFailure('cut');
    return;
  }
  final raw = StringBuffer();
  var shown = '';
  String? end;
  await for (final line
      in decoder.bind(response.stream).transform(const LineSplitter())) {
    if (!line.startsWith('data:')) continue;
    final data = line.substring(5).trim();
    if (data == '[DONE]') {
      end ??= 'stop';
      break;
    }
    final json = _decoded(data);
    if (json == null) continue;
    heard();
    final event = _readEvent(json);
    if (event.failure case final failure?) throw failure;
    end = event.end ?? end;
    if (event.text.isNotEmpty) {
      raw.write(event.text);
      final now = visibleAnswer('$raw');
      if (now != shown && now.isNotEmpty) onText(shown = now);
    }
    if (event.over) {
      end ??= 'stop';
      break;
    }
  }
  if (end == 'content_filter' || end == 'refusal') {
    throw const AiFailure('blocked');
  }
  if (_cut(end)) throw const AiFailure('cut');
  if (end == null && shown.isNotEmpty) throw const AiFailure('network');
  if (shown.isEmpty) throw const AiFailure('empty');
}

bool _cut(String? end) => end == 'length' || end == 'max_tokens';

({String text, String? end, bool over, AiFailure? failure}) _readEvent(
  Object? json,
) {
  var text = '';
  String? end;
  var over = false;
  if (json is! Map) {
    return (text: text, end: end, over: over, failure: null);
  }
  if (json['error'] != null || json['type'] == 'error') {
    return (text: text, end: end, over: over, failure: aiFailure(json));
  }
  switch (json['type']) {
    case 'content_block_delta':
      final delta = json['delta'];
      if (delta is Map && delta['type'] == 'text_delta') {
        text = '${delta['text'] ?? ''}';
      }
    case 'message_delta':
      final delta = json['delta'];
      if (delta is Map) end = delta['stop_reason'] as String?;
    case 'message_stop':
      over = true;
    case 'message':
      text = contentText([
        for (final block in json['content'] as List? ?? const [])
          if (block is Map && block['type'] == 'text') block,
      ]);
  }
  final choice = (json['choices'] as List?)?.whereType<Map>().firstOrNull;
  if (choice != null) {
    final part = choice['delta'] ?? choice['message'];
    if (part is Map) text = contentText(part['content']);
    end = choice['finish_reason'] as String?;
  }
  return (text: text, end: end, over: over, failure: null);
}

Future<({String text, AiFailure? failure})> askAiWhole(
  AiConfig c,
  List<Map<String, String>> messages, {
  Duration patience = aiPatience,
  int room = 0,
  Future<void>? stop,
}) async {
  var text = '';
  final end = Completer<AiFailure?>();
  void done([AiFailure? failure]) {
    if (!end.isCompleted) end.complete(failure);
  }

  final reading = askAi(c, messages, patience: patience, room: room).listen(
    (t) => text = t,
    onError: (Object e) => done(aiFailureOfError(e)),
    onDone: done,
    cancelOnError: true,
  );
  unawaited(stop?.then((_) => done(const AiFailure('stopped'))));
  final failure = await end.future;
  unawaited(reading.cancel());
  return (text: text, failure: failure);
}

Future<({AiFailure? failure, Duration took})> aiAnswers(
  AiConfig c,
  List<Map<String, String>> question, {
  Duration within = aiPatience,
  Future<void>? stop,
}) async {
  final time = Stopwatch()..start();
  final late = Completer<void>();
  final timer = Timer(within, late.complete);
  var failure = (await askAiWhole(
    c,
    question,
    room: 500,
    stop: Future.any([late.future, ?stop]),
  )).failure;
  timer.cancel();
  if (failure case final e?) {
    failure = e.kind == 'cut'
        ? null
        : e.kind == 'stopped' && late.isCompleted
        ? const AiFailure('timeout')
        : e.kind == 'error' && e.detail.startsWith('HTTP 4')
        ? AiFailure('model', detail: e.detail)
        : e;
  }
  return (failure: failure, took: late.isCompleted ? within : time.elapsed);
}
