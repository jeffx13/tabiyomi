import 'dart:convert';

import 'package:http/http.dart' show Request, Response;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/services/discovery/bangumi.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/trackers/base_tracker.dart';
import 'package:mangayomi/services/trackers/source_links.dart';
import 'package:mangayomi/services/trackers/tracker_response.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shiori/shiori.dart' show ShioriToastAction;
part 'bangumi_tracker.g.dart';

const bangumiTokenPage = 'https://next.bgm.tv/demo/access-token';

const _warnBefore = Duration(days: 30);

int? bangumiTokenDaysLeft(TrackPreference? account, {DateTime? now}) {
  final until = _oAuthOf(account)?.expiresIn;
  if (until == null) return null;
  final left = DateTime.fromMillisecondsSinceEpoch(until)
      .difference(now ?? DateTime.now());
  if (left.isNegative) return -1;
  return left > _warnBefore ? null : (left.inHours / 24).ceil();
}

String bangumiTokenText(AppLocalizations l10n, int days) => days < 0
    ? l10n.tracker_token_expired('Bangumi')
    : l10n.bangumi_token_runs_out(days);

OAuth? _oAuthOf(TrackPreference? account) => switch (account?.oAuth) {
  final String kept => OAuth.fromJson(jsonDecode(kept) as Map<String, dynamic>),
  null => null,
};

bool _warned = false;

@riverpod
class BangumiTracker extends _$BangumiTracker implements BaseTracker {
  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});

  @override
  void build({
    required int syncId,
    ItemType? itemType,
    required dynamic widgetRef,
  }) {}

  Future<bool> login(String token) async {
    final response = await _call('GET', '/v0/me', token: token);
    if (response.statusCode == 401) return false;
    final user = _answer(response) as Map<String, dynamic>;
    int? until;
    try {
      final status = await http.post(
        Uri.https('bgm.tv', '/oauth/token_status'),
        headers: {'User-Agent': bangumiHeaders['User-Agent']!},
        body: {'access_token': token},
      );
      final expires = (jsonDecode(status.body) as Map)['expires'];
      if (expires is int) until = expires * 1000;
    } catch (_) {}
    _warned = false;
    await widgetRef
        .read(tracksProvider(syncId: syncId).notifier)
        .login(
          TrackPreference(
            syncId: syncId,
            username: user['username'] as String,
            displayName: user['nickname'] as String?,
            avatarUrl: (user['avatar'] as Map?)?['large'] as String?,
            prefs: '',
            oAuth: jsonEncode(
              OAuth(accessToken: token, expiresIn: until).toJson(),
            ),
          ),
        );
    return true;
  }

  TrackPreference get _account =>
      widgetRef.read(tracksProvider(syncId: syncId))!;

  Future<Response> _call(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    String? token,
  }) async {
    var key = token;
    if (key == null) {
      final oAuth = _oAuthOf(_account)!;
      final until = oAuth.expiresIn;
      if (until != null && DateTime.now().millisecondsSinceEpoch > until) {
        await _signOut();
        throw TrackerHttpException(
          localizedMessage((l10n) => l10n.tracker_token_expired('Bangumi')),
          401,
        );
      }
      key = oAuth.accessToken!;
    }
    final request = Request(method, Uri.https('api.bgm.tv', path, query))
      ..headers.addAll({...bangumiHeaders, 'Authorization': 'Bearer $key'});
    if (body != null) request.body = jsonEncode(body);
    final response = await Response.fromStream(await http.send(request));
    if (response.statusCode == 401 && token == null) await _signOut();
    return response;
  }

  Object? _answer(Response response) {
    ensureTrackerAnswered('Bangumi', response);
    return response.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<void> _signOut() => widgetRef
      .read(tracksProvider(syncId: syncId).notifier)
      .expired('Bangumi');

  @override
  Future<bool> checkRefresh() async {
    final days = bangumiTokenDaysLeft(_account);
    if (days != null && days < 0) {
      await _signOut();
      return false;
    }
    if (days != null && !_warned) {
      _warned = true;
      botToast(
        localizedMessage((l10n) => bangumiTokenText(l10n, days)),
        second: 10,
        actions: [
          ShioriToastAction(
            localizedMessage((l10n) => l10n.bangumi_new_token),
            () => AppNavigator.push('/track'),
          ),
        ],
      );
    }
    return true;
  }

  static TrackStatus _statusOf(Object? type, bool isManga) => switch (type) {
    2 => TrackStatus.completed,
    3 => isManga ? TrackStatus.reading : TrackStatus.watching,
    4 => TrackStatus.onHold,
    5 => TrackStatus.dropped,
    _ => isManga ? TrackStatus.planToRead : TrackStatus.planToWatch,
  };

  static int _typeOf(TrackStatus status) => switch (status) {
    TrackStatus.completed => 2,
    TrackStatus.reading ||
    TrackStatus.watching ||
    TrackStatus.reReading ||
    TrackStatus.reWatching => 3,
    TrackStatus.onHold => 4,
    TrackStatus.dropped => 5,
    TrackStatus.planToRead || TrackStatus.planToWatch => 1,
  };

  @override
  List<TrackStatus> statusList(bool isManga) => [
    isManga ? TrackStatus.reading : TrackStatus.watching,
    TrackStatus.completed,
    TrackStatus.onHold,
    TrackStatus.dropped,
    isManga ? TrackStatus.planToRead : TrackStatus.planToWatch,
  ];

  @override
  String displayScore(int score) => '$score';

  @override
  (int, int) getScoreValue() => (10, 1);

  Future<Map<String, dynamic>> _subject(int id) async =>
      _answer(await _call('GET', '/v0/subjects/$id')) as Map<String, dynamic>;

  static int _length(Map subject) => switch (subject['eps']) {
    final int eps when eps > 0 => eps,
    _ => subject['total_episodes'] as int? ?? 0,
  };

  static String _title(Map subject) => switch (subject['name_cn']) {
    final String chinese when chinese.isNotEmpty => chinese,
    _ => subject['name'] as String? ?? '',
  };

  @override
  Future<Track?> findLibItem(Track track, bool isManga) async {
    final id = track.mediaId!;
    final response = await _call(
      'GET',
      '/v0/users/${_account.username}/collections/$id',
    );
    track.trackingUrl = entryUrl(syncId, id, track.itemType);
    // Bangumi answers 404 for uncollected subjects too
    if (response.statusCode == 404) {
      final subject = await _subject(id);
      track.totalChapter = _length(subject);
      if (isManga) track.totalVolumes = subject['volumes'] as int? ?? 0;
      return null;
    }
    final held = _answer(response) as Map<String, dynamic>;
    var subject = held['subject'] as Map<String, dynamic>;
    if (!isManga && (subject['eps'] as int? ?? 0) == 0) {
      subject = await _subject(id);
    }
    return track
      ..libraryId = id
      ..syncId = syncId
      ..status = _statusOf(held['type'], isManga)
      ..title = _title(subject)
      ..score = held['rate'] as int? ?? 0
      ..lastChapterRead = held['ep_status'] as int? ?? 0
      ..volumes = isManga ? held['vol_status'] as int? ?? 0 : null
      ..totalVolumes = isManga ? subject['volumes'] as int? ?? 0 : null
      ..totalChapter = _length(subject);
  }

  @override
  Future<Track> update(
    Track track,
    bool isManga, {
    Track? before,
    bool rated = false,
  }) async {
    final id = track.mediaId!;
    final isNew = track.libraryId == null;
    bool changed(int? value, int? was) =>
        isNew ? (value ?? 0) > 0 : value != was;
    final response = await _call(
      'POST',
      '/v0/users/-/collections/$id',
      body: {
        'type': _typeOf(track.status),
        if (rated || changed(track.score, before?.score))
          'rate': track.score ?? 0,
        if (isManga && changed(track.lastChapterRead, before?.lastChapterRead))
          'ep_status': track.lastChapterRead ?? 0,
        if (isManga && changed(track.volumes, before?.volumes))
          'vol_status': track.volumes ?? 0,
      },
    );
    _answer(response);
    final read = track.lastChapterRead ?? 0;
    if (!isManga && changed(read, before?.lastChapterRead)) {
      await _markEpisodes(
        id,
        read,
        lowered: !isNew && read < (before?.lastChapterRead ?? 0),
      );
    }
    track.libraryId = id;
    return track;
  }

  Future<void> _markEpisodes(
    int subjectId,
    int watched, {
    required bool lowered,
  }) async {
    final path = '/v0/users/-/collections/$subjectId/episodes';
    final episodes = <({int id, num sort, Object? type})>[];
    for (var offset = 0; ; offset += 1000) {
      final answer = _answer(
        await _call(
          'GET',
          path,
          query: {'episode_type': '0', 'limit': '1000', 'offset': '$offset'},
        ),
      ) as Map<String, dynamic>;
      final rows = answer['data'] as List? ?? const [];
      for (final row in rows.cast<Map>()) {
        final episode = row['episode'] as Map;
        episodes.add((
          id: episode['id'] as int,
          sort: episode['sort'] as num,
          type: row['type'],
        ));
      }
      if (rows.isEmpty || offset + 1000 >= (answer['total'] as int? ?? 0)) {
        break;
      }
    }
    episodes.sort((a, b) => a.sort.compareTo(b.sort));
    Future<void> mark(Iterable<int> ids, int type) async {
      if (ids.isEmpty) return;
      _answer(
        await _call(
          'PATCH',
          path,
          body: {'episode_id': ids.toList(), 'type': type},
        ),
      );
    }

    await mark([
      for (final episode in episodes.take(watched))
        if (episode.type != 2) episode.id,
    ], 2);
    if (lowered) {
      await mark([
        for (final episode in episodes.skip(watched))
          if (episode.type == 2) episode.id,
      ], 0);
    }
  }

  @override
  Future<void> remove(Track track, bool isManga) =>
      throw UnsupportedError('Bangumi takes nothing off a list');

  static String _format(Object? platform) => switch (platform) {
    'TV' => 'TV',
    '剧场版' => 'MOVIE',
    'OVA' => 'OVA',
    'WEB' => 'ONA',
    '漫画' => 'MANGA',
    '小说' => 'NOVEL',
    _ => '',
  };

  TrackSearch _entry(Map subject, ItemType type) {
    final id = subject['id'] as int;
    final date = '${subject['date'] ?? ''}';
    final score = switch (subject['rating']) {
      {'score': final num score} => score.toDouble(),
      _ => (subject['score'] as num?)?.toDouble(),
    };
    return TrackSearch(
      libraryId: id,
      mediaId: id,
      syncId: syncId,
      trackingUrl: entryUrl(syncId, id, type),
      title: _title(subject),
      originalTitle: subject['name'] as String?,
      names: [
        for (final name in [
          subject['name'],
          subject['name_cn'],
          ...bangumiAliases(subject['infobox']),
        ])
          if (name is String && name.isNotEmpty) name,
      ],
      summary:
          (subject['summary'] ?? subject['short_summary']) as String? ?? '',
      totalChapter: _length(subject),
      coverUrl: (subject['images'] as Map?)?['common'] as String? ?? '',
      startDate: date.length >= 4 ? date.substring(0, 4) : '',
      format: _format(subject['platform']),
      score: score == 0 ? null : score,
    );
  }

  @override
  Future<List<TrackSearch>> search(String query, bool isManga) async {
    final response = await _call(
      'POST',
      '/v0/search/subjects',
      query: {'limit': '30'},
      body: {
        'keyword': query,
        'sort': 'match',
        'filter': {
          'type': isManga ? [bangumiBook] : [bangumiAnime, bangumiLive],
        },
      },
    );
    final found = [
      for (final subject
          in (_answer(response) as Map)['data'] as List? ?? const [])
        subject as Map,
    ];
    final names = {for (final subject in found) subject['name']};
    return [
      for (final subject in found)
        if (_isOfKind(subject, isManga) &&
            !(isManga &&
                _volume.hasMatch('${subject['name']}') &&
                names.contains('${subject['name']}'.replaceFirst(_volume, ''))))
          _entry(subject, itemType ?? ItemType.anime),
    ];
  }

  static final _volume = RegExp(r'\s*[(（][0-9]+[)）]$');

  bool _isOfKind(Map subject, bool isManga) =>
      !isManga || _isNovel(subject) == (itemType == ItemType.novel);

  static bool _isNovel(Map subject) {
    if (subject['platform'] case final String platform
        when platform.isNotEmpty) {
      return platform == '小说';
    }
    var novel = 0;
    for (final tag in subject['tags'] as List? ?? const []) {
      novel += switch (tag) {
        {'name': '小说' || '轻小说' || '小说系列', 'count': final int count} => count,
        {'name': '漫画' || '漫画系列', 'count': final int count} => -count,
        _ => 0,
      };
    }
    return novel > 0;
  }

  @override
  Future<List<TrackSearch>> ranked(String by, bool isManga) async {
    final response = await _call(
      'GET',
      '/v0/subjects',
      query: {
        'type': '${isManga ? bangumiBook : bangumiAnime}',
        if (isManga) 'cat': itemType == ItemType.novel ? '1002' : '1001',
        'sort': 'rank',
        'limit': '50',
      },
    );
    return [
      for (final subject
          in (_answer(response) as Map)['data'] as List? ?? const [])
        _entry(subject as Map, itemType ?? ItemType.anime),
    ];
  }

  @override
  Future<List<TrackSearch>> listed(TrackStatus status, bool isManga) async {
    final entries = <TrackSearch>[];
    for (final type in isManga ? [bangumiBook] : [bangumiAnime, bangumiLive]) {
      entries.addAll(await _listedOf(type, status, isManga));
    }
    return entries;
  }

  Future<List<TrackSearch>> _listedOf(
    int type,
    TrackStatus status,
    bool isManga,
  ) async {
    final entries = <TrackSearch>[];
    for (var offset = 0; ; offset += 50) {
      final answer = _answer(
        await _call(
          'GET',
          '/v0/users/${_account.username}/collections',
          query: {
            'subject_type': '$type',
            'type': '${_typeOf(status)}',
            'limit': '50',
            'offset': '$offset',
          },
        ),
      ) as Map<String, dynamic>;
      final rows = answer['data'] as List? ?? const [];
      for (final row in rows.cast<Map>()) {
        if (row['subject'] case final Map subject
            when _isOfKind(subject, isManga)) {
          entries.add(
            _entry(subject, itemType ?? ItemType.anime)
              ..status = status.name
              ..lastChapterRead = row['ep_status'] as int? ?? 0,
          );
        }
      }
      if (rows.isEmpty || offset + 50 >= (answer['total'] as int? ?? 0)) {
        return entries;
      }
    }
  }
}
