import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/modules/lookup/ask_services.dart';
import 'package:mangayomi/modules/lookup/lookup_http.dart';

class AiModel {
  const AiModel(this.id, {this.free});

  final String id;

  final bool? free;
}

enum ModelUse {
  works,

  credit,

  access,

  unfit,

  slow;

  static ModelUse? after(AiFailure? failure) => switch (failure?.kind) {
    null || 'cut' || 'blocked' || 'tooLong' => works,
    'credit' || 'plan' => credit,
    'access' => access,
    'model' => unfit,
    'timeout' => slow,
    _ => null,
  };
}

typedef TriedModels = Map<String, Map<String, Map<String, Object?>>>;

typedef TriedModel = ({ModelUse use, double? seconds, DateTime at});

/// Hashed so the API key is not stored
String _account(AiConfig c) {
  final own = sha256.convert(utf8.encode('${c.url}\n${c.key}')).toString();
  return '${c.service.id} ${own.substring(0, 12)}';
}

bool _costs(AiConfig c, String model) =>
    c.service.group == AiGroup.paid ||
    _isOpenRouter(c) && !model.endsWith(':free');

bool _isOpenRouter(AiConfig c) => c.url.contains('openrouter.ai');

TriedModels? tried(
  TriedModels tried,
  AiConfig c,
  AiFailure? failure, {
  Duration? took,
  DateTime? now,
}) {
  final use = ModelUse.after(failure)?.name;
  if (use == null) return null;
  final account = _account(c);
  final before = tried[account] ?? const {};
  final gone = !_costs(c, c.model)
      ? null
      : use == ModelUse.works.name
      ? ModelUse.credit.name
      : use == ModelUse.credit.name
      ? ModelUse.works.name
      : null;
  final whole = const {null, 'cut', 'timeout'}.contains(failure?.kind);
  final ms = (whole ? took?.inMilliseconds : null) ?? before[c.model]?['ms'];
  return {
    for (final MapEntry(:key, :value) in tried.entries)
      if (!key.startsWith('${c.service.id} ')) key: value,
    account: {
      for (final MapEntry(:key, :value) in before.entries)
        if (value['use'] != gone || !_costs(c, key)) key: value,
      c.model: {
        'use': use,
        'ms': ?ms,
        'at': (now ?? DateTime.now()).millisecondsSinceEpoch,
      },
    },
  };
}

enum AskSort { both, fast, smart }

List<T> sortModels<T>(
  Iterable<T> models,
  AskSort by, {
  required int? Function(T) score,
  required double? Function(T) seconds,
}) {
  (int, double) rank(T model) {
    final q = score(model), s = seconds(model);
    return switch (by) {
      AskSort.both when q != null && s != null => (0, -q * 8 / (8 + s)),
      AskSort.fast when s != null => (0, s),
      _ when q != null => (1, -q.toDouble()),
      _ when s != null => (2, s),
      _ => (3, 0),
    };
  }

  final list = [...models];
  mergeSort(
    list,
    compare: (a, b) {
      final (x, y) = (rank(a), rank(b));
      return x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.compareTo(y.$2);
    },
  );
  return list;
}

class AiOffer {
  const AiOffer(this.config, this.models, {this.unpaid = false});

  final AiConfig config;

  final List<AiModel> models;

  final bool unpaid;

  Map<String, TriedModel> seen(TriedModels tried) => {
    for (final MapEntry(:key, :value)
        in (tried[_account(config)] ?? const {}).entries)
      if (ModelUse.values.asNameMap()[value['use']] case final use?)
        key: (
          use: use,
          seconds: switch (value['ms']) {
            final num ms => ms / 1000,
            _ => null,
          },
          at: DateTime.fromMillisecondsSinceEpoch(switch (value['at']) {
            final num at => at.toInt(),
            _ => 0,
          }),
        ),
  };

  Map<String, ModelUse> uses(TriedModels tried) {
    final known = {
      for (final MapEntry(:key, :value) in seen(tried).entries) key: value.use,
    };
    final broke = unpaid || known.containsValue(ModelUse.credit);
    return {
      for (final AiModel(:id, :free) in models)
        id:
            ?known[id] ??
            (broke && !(free ?? false) && _costs(config, id)
                ? ModelUse.credit
                : null),
    };
  }
}

final _otherKind = RegExp(
  'embed|rerank|guard|moderation|transcri|whisper|diffusion|image|banana|dall-e|'
  'video|audio|speech|orpheus|lyria|cogview|realtime|robotics|computer-use|'
  'deep-research|antigravity|gemini-omni|turbo-instruct|davinci|babbage|'
  '(^|[^a-z])(asr|bge|decision|e5|flux|genie|gte|live|music|ocr|sora|tts|veo|voice)([^a-z]|\$)',
);

bool _writesText(String id, Map entry) {
  final design = entry['architecture'];
  final gives =
      (design is Map ? design['output_modalities'] : null) ??
      entry['output_modalities'];
  final servedAt = entry['endpoints'];
  final does = entry['supportedGenerationMethods'];
  return !_otherKind.hasMatch(id.toLowerCase()) &&
      (gives is! List || gives.length == 1 && gives.single == 'text') &&
      (servedAt is! List ||
          servedAt.any((a) => '$a'.endsWith('/chat/completions'))) &&
      (does is! List || does.contains('generateContent')) &&
      entry['max_completion_tokens'] != 0 &&
      entry['active'] != false;
}

final _edition = RegExp(r'-(\d{4}-\d\d-\d\d|20\d{6}|00\d)$');

Future<AiOffer> aiModels(AiConfig c) async {
  final base = c.url.replaceFirst(RegExp(r'/chat/completions$'), '');
  // Only Gemini's native list says what a model can do, not the OpenAI one
  final native = c.service.id == 'gemini' && base.endsWith('/openai')
      ? base.substring(0, base.length - '/openai'.length)
      : null;
  try {
    final account = _isOpenRouter(c) && c.key.isNotEmpty
        ? _get(
            Uri.parse('$base/key'),
            aiHeaders(c),
          ).then<Object?>((v) => v, onError: (Object _) => null)
        : null;
    final list = await (native == null
        ? _get(
            Uri.parse(
              '$base/models${c.service.anthropic ? '?limit=1000' : ''}',
            ),
            aiHeaders(c),
          )
        : _get(Uri.parse('$native/models?pageSize=1000'), {
            for (final MapEntry(:value) in aiHeaders(c).entries)
              'x-goog-api-key': value.replaceFirst('Bearer ', ''),
          }));
    final entries = list is Map ? list['data'] ?? list['models'] : list;
    final found = <String, AiModel>{};
    for (final entry in entries is List ? entries : const []) {
      if (entry is! Map) continue;
      final id = '${entry['id'] ?? entry['name'] ?? ''}'.replaceFirst(
        'models/',
        '',
      );
      if (id.isEmpty || !_writesText(id, entry)) continue;
      final price = _isOpenRouter(c) ? entry['pricing'] : null;
      found[id] = AiModel(
        id,
        free: price is! Map
            ? null
            : ['prompt', 'completion', 'request'].every(
                (part) => (num.tryParse('${price[part] ?? 0}') ?? 1) == 0,
              ),
      );
    }
    found.removeWhere(
      (id, _) =>
          _edition.hasMatch(id) &&
          found.containsKey(id.replaceFirst(_edition, '')),
    );
    int rank(AiModel m) => m.id == c.service.model
        ? 0
        : m.free ?? false
        ? 1
        : 2;
    final said = await account;
    final data = said is Map ? said['data'] : null;
    return AiOffer(
      c,
      found.values.toList()..sort((a, b) {
        final by = rank(a).compareTo(rank(b));
        return by != 0 ? by : a.id.toLowerCase().compareTo(b.id.toLowerCase());
      }),
      unpaid: data is Map && data['is_free_tier'] == true,
    );
  } catch (e) {
    throw aiFailureOfError(e);
  }
}

Future<Object?> _get(Uri uri, Map<String, String> headers) async {
  final request = http.Request('GET', uri)
    // A redirect would send the API key to another address
    ..followRedirects = false
    ..headers.addAll(headers);
  final response = await lookupClient
      .send(request)
      .then(http.Response.fromStream)
      .timeout(const Duration(seconds: 20));
  final body = utf8.decode(response.bodyBytes, allowMalformed: true);
  if (response.statusCode != 200) {
    throw aiFailure(
      body,
      status: response.statusCode,
      headers: response.headers,
    );
  }
  try {
    return jsonDecode(body);
  } on FormatException {
    return null;
  }
}

const _modelsAtOnce = 4;

/// Keyless services allow about two requests a minute, so go one by one
int modelsAtOnce(AiConfig c) =>
    c.service.group == AiGroup.keyless ? 1 : _modelsAtOnce;

Future<void> tryModels(
  AiConfig c,
  Iterable<String> models, {
  required List<Map<String, String>> question,
  required Duration within,
  required bool Function() gone,
  required void Function(AiConfig asked, AiFailure? failure, Duration took)
  tell,
  void Function(List<String> models)? leftOut,
  Future<void>? stop,
}) async {
  final left = [...models];
  var stopped = false;
  unawaited(stop?.then((_) => stopped = true));
  Future<void> some() async {
    while (left.isNotEmpty && !stopped && !gone()) {
      final asked = c.withModel(left.removeAt(0));
      final (:failure, :took) = await aiAnswers(
        asked,
        question,
        within: within,
        stop: stop,
      );
      tell(asked, failure, took);
      final without = [
        for (final model in left)
          if (switch (failure?.kind) {
            'key' || 'network' => true,
            'limit' => c.service.group == AiGroup.keyless,
            'credit' => _costs(c, asked.model) && _costs(c, model),
            _ => false,
          })
            model,
      ];
      if (without.isEmpty) continue;
      left.removeWhere(without.contains);
      leftOut?.call(without);
    }
  }

  await Future.wait([for (var i = 0; i < modelsAtOnce(c); i++) some()]);
}
