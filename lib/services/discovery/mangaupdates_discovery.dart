import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mangayomi/services/discovery/discovery_media.dart';
import 'package:mangayomi/services/discovery/service_availability.dart';
import 'package:mangayomi/utils/constant.dart';
import 'package:mangayomi/utils/extensions/string_extensions.dart';

const mangaUpdatesSyncId = 0;

const _series = 'https://api.mangaupdates.com/v1/series';
const _timeout = Duration(seconds: 15);
const _adultGenres = ['Adult', 'Hentai', 'Smut'];

enum NovelShelf {
  bestRated('rating'),
  mostRead('list_reading');

  const NovelShelf(this.orderBy);
  final String orderBy;
}

Future<List<DiscoveryMedia>> fetchNovelShelf(
  NovelShelf shelf, {
  bool adult = false,
}) async {
  final answer = await _ask(
    (client) => client.post(
      Uri.parse('$_series/search'),
      headers: const {
        'Content-Type': 'application/json',
        'User-Agent': metadataApiUserAgent,
      },
      body: jsonEncode({
        'type': ['Novel'],
        'orderby': shelf.orderBy,
        'page': 1,
        'perpage': 25,
        if (!adult) 'exclude_genre': _adultGenres,
      }),
    ),
  );
  return [
    for (final result in answer['results'] as List? ?? const [])
      _novel(result['record'] as Map<String, dynamic>),
  ];
}

Future<DiscoveryMedia> fetchNovel(int id) async => _novel(
  await _ask(
    (client) => client.get(
      Uri.parse('$_series/$id'),
      headers: const {'User-Agent': metadataApiUserAgent},
    ),
  ),
);

Future<Map<String, dynamic>> _ask(
  Future<http.Response> Function(http.Client client) send,
) async {
  const service = DiscoveryService.mangaUpdates;
  final known = ServiceAvailability.outage(service);
  if (known != null) throw known;
  final client = http.Client();
  try {
    final response = await send(client).timeout(_timeout);
    final status = response.statusCode;
    if (status == 403 || status == 429 || status >= 500) {
      throw ServiceAvailability.markDown(service, 'HTTP $status');
    }
    if (status != 200) throw DiscoveryUnavailable(service, 'HTTP $status');
    ServiceAvailability.markUp(service);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  } on TimeoutException {
    throw ServiceAvailability.markDown(
      service,
      'did not answer within ${_timeout.inSeconds}s',
      cooldown: const Duration(minutes: 2),
    );
  } on Exception catch (e) {
    if (isNetworkFailure(e)) {
      throw DiscoveryUnavailable(service, 'network failure\n$e');
    }
    rethrow;
  } finally {
    client.close();
  }
}

final _markdownLink = RegExp(r'\[([^\]]*)\]\([^)]*\)');
final _nameMarker = RegExp(
  r'\s*[(（][^()（）]*(?:novel|ranobe|小[说説說]|ノベル|소설|новел|ранобэ)[^()（）]*[)）]\s*$',
  caseSensitive: false,
);

String _plainName(String name) =>
    name.htmlToPlainText().replaceFirst(_nameMarker, '');

DiscoveryMedia _novel(Map<String, dynamic> json) {
  final title = _plainName(json['title'] as String);
  final others = [
    for (final other in json['associated'] as List? ?? const [])
      _plainName(other['title'] as String),
  ];
  final rating = json['bayesian_rating'] as num?;
  return DiscoveryMedia(
    id: json['series_id'] as int,
    source: DiscoveryService.mangaUpdates,
    romaji: title,
    english: englishName(title, others),
    native: nativeName(others),
    synonyms: others,
    coverImage: json['image']?['url']?['original'] as String?,
    description: (json['description'] as String?)
        ?.replaceAllMapped(_markdownLink, (m) => m[1]!)
        .replaceAll('**', '')
        .htmlToPlainText(),
    averageScore: rating == null ? null : (rating * 10).round(),
    genres: [
      for (final genre in json['genres'] as List? ?? const [])
        genre['genre'] as String,
    ],
    startYear: int.tryParse('${json['year']}'),
  );
}

final _kana = RegExp(r'[\u3040-\u30FF]');
final _han = RegExp(r'\p{Script=Han}', unicode: true);
final _hangul = RegExp(r'\p{Script=Hangul}', unicode: true);

String? nativeName(List<String> names) =>
    names.where(_kana.hasMatch).firstOrNull ??
    names.where((n) => _han.hasMatch(n) && !_hangul.hasMatch(n)).firstOrNull;

final _plainLatin = RegExp(r'^[\x20-\x7e‘’“”…]+$');
final _word = RegExp('[a-z]+');
final _romaji = RegExp(
  r'^(?:(?:[kgnhbpmr]y|sh|ch|ts|[kgsztdnhbpmyrwfj])?[aiueo]|n|([kstp])(?=\1))+$',
);
const _englishWords = {
  'the',
  'of',
  'and',
  'a',
  'an',
  'my',
  'is',
  'in',
  'with',
  'for',
  'from',
  'i',
  'you',
  'on',
  'at',
  'how',
  'who',
  'that',
  'this',
};
const _foreignWords = {
  'le',
  'la',
  'les',
  'el',
  'los',
  'las',
  'der',
  'die',
  'das',
  'il',
  'du',
  'des',
  'y',
  'et',
  'und',
  'un',
  'una',
  'une',
};

String? englishName(String title, List<String> others) {
  int score(String name) {
    if (!_plainLatin.hasMatch(name)) return 0;
    final words = [for (final m in _word.allMatches(name.toLowerCase())) m[0]!];
    if (words.any(_foreignWords.contains) ||
        !words.any((w) => w.length > 2 && !_romaji.hasMatch(w))) {
      return 0;
    }
    return 1 + words.where(_englishWords.contains).length;
  }

  String? best;
  var points = score(title);
  for (final name in others) {
    if (score(name) > points) {
      points = score(name);
      best = name;
    }
  }
  return best;
}
