library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mangayomi/utils/constant.dart';

const bangumiBook = 1, bangumiAnime = 2, bangumiLive = 6;

typedef BangumiSubject = ({
  int id,
  String name,
  String? chinese,
  List<String> others,
  int type,
  String platform,
});

typedef BangumiEpisode = ({int sort, int ep, DateTime? day, String name});

const bangumiHeaders = {
  'Content-Type': 'application/json',
  'User-Agent': metadataApiUserAgent,
};
const _limit = Duration(seconds: 30);
const _page = 100;

List<String> bangumiAliases(Object? infobox) => [
  if (infobox case final List box)
    for (final row in box)
      if (row case {'key': '别名', 'value': final value})
        for (final other in value is List ? value : [value])
          if (other case String() || {'v': String()})
            other is Map ? other['v'] as String : other as String,
];

typedef BangumiEntry = ({
  int id,
  String name,
  String chinese,
  String platform,
  int episodes,
  DateTime? day,
});

const _chainLimit = 40;

Future<List<BangumiEntry>> bangumiSeasonChain(int id) async {
  final client = http.Client();
  Future<Object?> get(String path) async {
    final response = await client
        .get(Uri.https('api.bgm.tv', path), headers: bangumiHeaders)
        .timeout(_limit);
    if (response.statusCode != 200) {
      throw http.ClientException('Bangumi answered ${response.statusCode}');
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  final known = {id};
  final next = [id];
  final chain = <BangumiEntry>[];
  try {
    while (next.isNotEmpty) {
      final at = next.removeAt(0);
      final [subject, relations] = await Future.wait([
        get('/v0/subjects/$at'),
        get('/v0/subjects/$at/subjects'),
      ]);
      subject as Map;
      chain.add((
        id: at,
        name: subject['name'] as String? ?? '',
        chinese: subject['name_cn'] as String? ?? '',
        platform: subject['platform'] as String? ?? '',
        episodes: subject['eps'] as int? ?? 0,
        day: _day(subject['date']),
      ));
      for (final related in relations as List) {
        if (related
            case {
              'id': final int other,
              'type': bangumiAnime,
              'relation': '续集' || '前传',
            }
            when known.length < _chainLimit && known.add(other)) {
          next.add(other);
        }
      }
    }
  } finally {
    client.close();
  }
  return chain..sort(
    (a, b) => (a.day ?? DateTime(9999)).compareTo(b.day ?? DateTime(9999)),
  );
}

Future<List<BangumiSubject>> searchBangumi(
  String keyword, {
  List<int> kinds = const [bangumiAnime, bangumiLive],
  int limit = 20,
}) async {
  final response = await http
      .post(
        Uri.https('api.bgm.tv', '/v0/search/subjects', {'limit': '$limit'}),
        headers: bangumiHeaders,
        body: jsonEncode({
          'keyword': keyword,
          'sort': 'match',
          'filter': {'type': kinds},
        }),
      )
      .timeout(_limit);
  return [
    for (final show in _answer(response)['data'] as List)
      if (show case {'name': final String name})
        (
          id: show['id'] as int? ?? 0,
          name: name,
          chinese: switch (show['name_cn']) {
            final String chinese when chinese.isNotEmpty => chinese,
            _ => null,
          },
          others: [
            if (show case {'name_cn': final String chinese}) chinese,
            ...bangumiAliases(show['infobox']),
          ],
          type: show['type'] as int? ?? bangumiAnime,
          platform: show['platform'] as String? ?? '',
        ),
  ];
}

Future<double?> scoreOfBangumi(int subjectId) async {
  final response = await http
      .get(
        Uri.https('api.bgm.tv', '/v0/subjects/$subjectId'),
        headers: bangumiHeaders,
      )
      .timeout(_limit);
  if (response.statusCode != 200) {
    throw http.ClientException('Bangumi answered ${response.statusCode}');
  }
  return switch (jsonDecode(utf8.decode(response.bodyBytes))) {
    {'rating': {'score': final num score}} when score > 0 => score.toDouble(),
    _ => null,
  };
}

Future<List<BangumiEpisode>> episodesOfBangumi(int subjectId) async {
  final episodes = <BangumiEpisode>[];
  for (var offset = 0; ; offset += _page) {
    final response = await http
        .get(
          Uri.https('api.bgm.tv', '/v0/episodes', {
            'subject_id': '$subjectId',
            'type': '0',
            'limit': '$_page',
            'offset': '$offset',
          }),
          headers: bangumiHeaders,
        )
        .timeout(_limit);
    final answer = _answer(response);
    final rows = answer['data'] as List;
    for (final row in rows) {
      if (row case {'sort': final num sort} when sort == sort.truncate()) {
        final chinese = row['name_cn'] as String? ?? '';
        episodes.add((
          sort: sort.toInt(),
          ep: (row['ep'] as num?)?.toInt() ?? 0,
          day: _day(row['airdate']),
          name: chinese.isNotEmpty ? chinese : row['name'] as String? ?? '',
        ));
      }
    }
    if (rows.isEmpty || offset + _page >= (answer['total'] as int? ?? 0)) {
      return episodes;
    }
  }
}

Map<Object?, Object?> _answer(http.Response response) {
  final status = response.statusCode;
  if (status >= 500) throw TimeoutException('Bangumi answered $status');
  if (status == 429) throw http.ClientException('Bangumi has had enough');
  final answer = jsonDecode(utf8.decode(response.bodyBytes));
  if (answer is! Map || answer['data'] is! List) {
    throw FormatException('Not a list from Bangumi', '$answer');
  }
  return answer;
}

/// Bangumi uses an empty date or 2099-12-31 for unknown
DateTime? _day(Object? airdate) {
  final day = DateTime.tryParse('$airdate');
  return day == null || day.year >= 2099 ? null : day;
}
