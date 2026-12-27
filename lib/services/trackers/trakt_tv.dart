import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:mangayomi/services/external_browser.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/track_search.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/providers/track_providers.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/discovery/trakt_discovery.dart';
import 'package:mangayomi/utils/log/logger.dart';

import 'base_tracker.dart';
import 'expiring_oauth_tracker.dart';
import 'tracker_cover.dart';
import 'tracker_response.dart';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/utils/error_toast.dart';
part 'trakt_tv.g.dart';

typedef TraktEpisode = (int season, int number);

List<TraktEpisode> traktWatchedEpisodes(List history) => {
  for (final e in history)
    if (e
        case {
          'type': 'episode',
          'episode': {'season': final int season, 'number': final int number},
        }
        when season != 0)
      (season, number),
}.sorted((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);

List<TraktEpisode> traktEpisodes(List seasons) => [
  for (final season in seasons)
    if (season case {'number': final int number, 'episodes': final List all}
        when number > 0)
      for (final episode in all)
        if (episode case {'number': final int at}) (number, at),
];

Iterable<TraktEpisode> traktUnwatched(
  int count,
  List<TraktEpisode> watched,
  List<TraktEpisode> all,
) => (all.isEmpty ? [for (var i = 1; i <= count; i++) (1, i)] : all)
    .take(count)
    .skip(watched.length)
    .where((episode) => !watched.contains(episode));

List<Map<String, dynamic>> traktSeasonPayload(
  Iterable<TraktEpisode> episodes, [
  String? watchedAt,
]) => [
  for (final MapEntry(key: season, value: list) in groupBy(
    episodes,
    (e) => e.$1,
  ).entries)
    {
      'number': season,
      'episodes': [
        for (final (_, number) in list)
          {'watched_at': ?watchedAt, 'number': number},
      ],
    },
];

@riverpod
class TraktTv extends _$TraktTv
    with ExpiringOAuthTracker
    implements BaseTracker {
  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
  static const _baseOAuthUrl = 'https://api.trakt.tv/oauth';
  static const _baseApiUrl = 'https://api.trakt.tv';
  static final _isDesktop = (Platform.isWindows || Platform.isLinux);
  static final _redirectUri = _isDesktop
      ? 'http://localhost:43824'
      : 'mangayomi://';
  static const _clientId = traktClientId;
  static const _clientSecret =
      'b512565ad92d4179290de257b6e435d03ee47b2e4371b3bd918081beb6121734';

  @override
  void build({
    required int syncId,
    required ItemType? itemType,
    required dynamic widgetRef,
  }) {}

  Future<bool?> login() async {
    final callbackUrlScheme = _isDesktop
        ? 'http://localhost:43824'
        : 'mangayomi';
    final loginUrl = _authUrl();

    try {
      final uri = await ExternalBrowser.openOAuth(
        "$loginUrl&redirect_uri=$_redirectUri",
        port: 43824,
        callbackUrlScheme: callbackUrlScheme,
      );
      final code = uri?.queryParameters['code'];
      if (code == null) return null;

      final oAuthData = await _getOAuth(code);
      final oAuth = buildExpiringOAuth(oAuthData, _clientId);
      final username = await _getUserName(oAuth.accessToken!);
      _saveOAuth(username, oAuth);

      return true;
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'trakt_tv');
      return false;
    }
  }

  static int _lengthOf(Map show) =>
      const ['ended', 'canceled'].contains(show['status'])
      ? show['aired_episodes'] as int? ?? 0
      : 0;

  TrackSearch _entry(Map node, {required bool film}) {
    final length = film ? 1 : _lengthOf(node);
    return TrackSearch(
      mediaId: node['ids']?['trakt'],
      syncId: syncId,
      title: node['title'] ?? '',
      summary: node['overview'] ?? '',
      totalChapter: length,
      aired: length > 0 ? null : node['aired_episodes'],
      coverUrl: traktCoverUrl(node),
      score: (node['rating'] as num?)?.toDouble(),
      startDate: '${node['year'] ?? ''}',
      publishingType: film ? 'movie' : 'show',
      publishingStatus: node['status'],
      trackingUrl:
          'https://trakt.tv/${film ? 'movies' : 'shows'}/${node['ids']?['slug']}',
    );
  }

  @override
  Future<List<TrackSearch>> ranked(String by, bool isManga) async {
    final kind = isManga ? 'movie' : 'show';
    final url = Uri.parse('$_baseApiUrl/${kind}s/$by').replace(
      queryParameters: {
        'extended': 'full,images',
        'clientId': _clientId,
        'limit': '50',
      },
    );
    final result = await _makeGetRequest(url, await getAccessToken());
    return [
      for (final row in jsonDecode(result.body) as List? ?? const [])
        _entry(row[kind] ?? row, film: isManga),
    ];
  }

  @override
  Future<List<TrackSearch>> listed(TrackStatus status, bool isManga) async {
    final list = switch (status) {
      TrackStatus.planToWatch => 'watchlist',
      TrackStatus.watching || TrackStatus.completed => 'watched',
      _ => null,
    };
    if (list == null) return const [];
    final kind = isManga ? 'movie' : 'show';
    final result = await _makeGetRequest(
      Uri.parse('$_baseApiUrl/sync/$list/${kind}s?extended=full,images'),
      await getAccessToken(),
    );
    final rows = [
      for (final row in jsonDecode(result.body) as List? ?? const [])
        if (row[kind] != null) row as Map,
    ];
    String changed(Map row) =>
        '${row['last_watched_at'] ?? row['listed_at'] ?? ''}';
    rows.sort((a, b) => changed(b).compareTo(changed(a)));
    return [for (final row in rows) ?_listed(row, status, film: isManga)];
  }

  TrackSearch? _listed(Map row, TrackStatus status, {required bool film}) {
    final entry = _entry(row[film ? 'movie' : 'show'], film: film);
    if (status == TrackStatus.planToWatch) {
      return entry
        ..status = status.name
        ..lastChapterRead = 0;
    }
    final seen = film ? 1 : traktEpisodes(row['seasons'] ?? const []).length;
    final all = entry.totalChapter!;
    final now = all > 0 && seen >= all
        ? TrackStatus.completed
        : TrackStatus.watching;
    if (now != status) return null;
    return entry
      ..status = status.name
      ..lastChapterRead = seen;
  }

  @override
  Future<Track?> findLibItem(Track track, bool isManga) async {
    final accessToken = await getAccessToken();
    final isMovie = _isMovie(track);
    final type = isMovie ? "movies" : "shows";
    if (!isMovie) {
      track.totalChapter = await _showLength(track.mediaId!, accessToken);
    }

    final data = await _history(type, track.mediaId!, accessToken);
    if (data.isNotEmpty) {
      if (isMovie) {
        track.lastChapterRead = 1;
        track.status = TrackStatus.completed;
      } else {
        track.lastChapterRead = traktWatchedEpisodes(data).length;
        if ((track.totalChapter ?? 0) > 0 &&
            (track.lastChapterRead ?? 0) >= (track.totalChapter ?? 0)) {
          track.status = TrackStatus.completed;
        } else {
          track.status = TrackStatus.watching;
        }
      }
      track.finishedReadingDate = track.status == TrackStatus.completed
          ? DateTime.tryParse(data.firstOrNull?["watched_at"] ?? "")
                ?.millisecondsSinceEpoch
          : 0;
      return track;
    }

    final watchlist = await _makeGetRequest(
      Uri.parse('$_baseApiUrl/sync/watchlist/$type')
          .replace(queryParameters: {"extended": "full"}),
      accessToken,
    );
    final waiting = (jsonDecode(watchlist.body) as List).any(
      (e) => e[isMovie ? 'movie' : 'show']?['ids']?['trakt'] == track.mediaId,
    );
    if (!waiting) return null;
    track.status = TrackStatus.planToWatch;
    track.lastChapterRead = 0;
    return track;
  }

  Future<int> _showLength(int mediaId, String accessToken) async {
    final result = await _makeGetRequest(
      Uri.parse('$_baseApiUrl/shows/$mediaId?extended=full'),
      accessToken,
    );
    return _lengthOf(jsonDecode(result.body) as Map);
  }

  bool _isMovie(Track track) =>
      track.trackingUrl?.startsWith('https://trakt.tv/movies/') ?? false;

  Future<List> _history(String type, int mediaId, String accessToken) async {
    final result = await _makeGetRequest(
      Uri.parse('$_baseApiUrl/sync/history/$type/$mediaId').replace(
        queryParameters: {"extended": "full", "page": "1", "limit": "3000"},
      ),
      accessToken,
    );
    return jsonDecode(result.body) as List? ?? const [];
  }

  @override
  Future<List<TrackSearch>> search(String query, bool isManga) async {
    final accessToken = await getAccessToken();
    final url = Uri.parse('$_baseApiUrl/search/movie,show').replace(
      queryParameters: {
        'query': query,
        'extended': 'full,images',
        'clientId': _clientId,
        'limit': '15',
      },
    );
    final result = await _makeGetRequest(url, accessToken);
    return [
      for (final row in jsonDecode(result.body) as List? ?? const [])
        _entry(row[row['type']], film: row['type'] == 'movie'),
    ];
  }

  @override
  List<TrackStatus> statusList(bool isManga) => [
    TrackStatus.watching,
    TrackStatus.completed,
    TrackStatus.planToWatch,
  ];

  @override
  Future<Track> update(
    Track track,
    bool isManga, {
    Track? before,
    bool rated = false,
  }) async {
    final accessToken = await getAccessToken();
    final isMovie = _isMovie(track);
    Future<void> send(String list, [Map<String, Object> more = const {}]) =>
        _makePostRequest(
          Uri.parse('$_baseApiUrl/sync/$list')
              .replace(queryParameters: {'clientId': _clientId}),
          accessToken,
          {
            isMovie ? 'movies' : 'shows': [
              {
                'ids': {'trakt': track.mediaId},
                ...more,
              },
            ],
          },
        );
    final now = DateTime.timestamp().toIso8601String();
    final total = track.totalChapter ?? 0;
    final count = track.status == TrackStatus.completed && total > 0
        ? total
        : track.lastChapterRead ?? 0;
    final lowered = !isMovie && count < (before?.lastChapterRead ?? 0);
    final planned = track.status == TrackStatus.planToWatch;

    if (lowered || !isMovie && !planned && count > 0) {
      final watched = traktWatchedEpisodes(
        await _history('shows', track.mediaId!, accessToken),
      );
      // Trakt rejects an empty list and counts a resent episode as another play
      if (lowered && count < watched.length) {
        await send('history/remove', {
          'seasons': traktSeasonPayload(watched.skip(count)),
        });
      } else if (!lowered && count > watched.length) {
        final seasons = await _makeGetRequest(
          Uri.parse('$_baseApiUrl/shows/${track.mediaId}/seasons')
              .replace(queryParameters: {'extended': 'episodes'}),
          accessToken,
        );
        final missing = traktUnwatched(
          count,
          watched,
          traktEpisodes(jsonDecode(seasons.body) as List),
        );
        if (missing.isNotEmpty) {
          await send('history', {'seasons': traktSeasonPayload(missing, now)});
        }
      }
    }

    if (planned) {
      await send('watchlist');
    } else if (isMovie) {
      final plays = await _history('movies', track.mediaId!, accessToken);
      if (plays.isEmpty) await send('history', {'watched_at': now});
    }

    final score = track.score ?? 0;
    if (rated || before == null && score > 0) {
      await send(score > 0 ? 'ratings' : 'ratings/remove', {
        if (score > 0) 'rating': score,
      });
    }
    return track;
  }

  @override
  Future<void> remove(Track track, bool isManga) async {
    final accessToken = await getAccessToken();
    for (final list in const ['history', 'watchlist', 'ratings']) {
      await _makePostRequest(
        Uri.parse('$_baseApiUrl/sync/$list/remove'),
        accessToken,
        {
          _isMovie(track) ? 'movies' : 'shows': [
            {
              'ids': {'trakt': track.mediaId},
            },
          ],
        },
      );
    }
  }

  @override
  String get trackerName => "Trakt.tv";

  @override
  Future<OAuth?> refreshOAuth(OAuth oldOAuth) async {
    final cid = oldOAuth.clientId ?? _clientId;
    final params = {
      'refresh_token': oldOAuth.refreshToken,
      'client_id': cid,
      'client_secret': _clientSecret,
      'redirect_uri': _redirectUri,
      'grant_type': 'refresh_token',
    };
    final response = await http.post(
      Uri.parse('$_baseOAuthUrl/token'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(params),
    );
    if (response.statusCode == 400 || response.statusCode == 401) {
      return null;
    }
    if (response.statusCode != 200) {
      throw Exception('Token refresh: HTTP ${response.statusCode}');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return buildExpiringOAuth(body, cid);
  }

  void _saveOAuth(String username, OAuth oAuth) {
    widgetRef
        .read(tracksProvider(syncId: syncId).notifier)
        .login(
          TrackPreference(
            syncId: syncId,
            username: username,
            prefs: "",
            oAuth: jsonEncode(oAuth.toJson()),
          ),
        );
  }

  Future<String> _getUserName(String accessToken) async {
    final response = await _makeGetRequest(
      Uri.parse('$_baseApiUrl/users/settings'),
      accessToken,
    );
    return "${jsonDecode(response.body)['user']['username']}";
  }

  String _authUrl() {
    return '$_baseOAuthUrl/authorize?client_id=$_clientId&response_type=code';
  }

  Future<dynamic> _getOAuth(String code) async {
    final params = {
      'code': code,
      'client_id': _clientId,
      'client_secret': _clientSecret,
      'redirect_uri': _redirectUri,
      'grant_type': 'authorization_code',
    };
    final response = await http.post(
      Uri.parse('$_baseOAuthUrl/token'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(params),
    );
    return jsonDecode(response.body);
  }

  Future<Response> _makeGetRequest(Uri url, String accessToken) async {
    final response = await http.get(
      url,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'trakt-api-key': _clientId,
        'trakt-api-version': "2",
        'Content-Type': 'application/json',
      },
    );
    ensureTrackerAnswered(trackerName, response);
    return response;
  }

  Future<Response> _makePostRequest(
    Uri url,
    String accessToken,
    Object? body,
  ) async {
    final response = await http.post(
      url,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'trakt-api-key': _clientId,
        'trakt-api-version': "2",
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    );
    ensureTrackerUpdateAccepted('Trakt', response);
    return response;
  }

  @override
  String displayScore(int score) {
    return score.toString();
  }

  @override
  (int, int) getScoreValue() {
    return (10, 1);
  }

  @override
  Future<bool> checkRefresh() async {
    try {
      await getAccessToken();
      AppLogger.log("Refreshed Trakt.tv token!");
      return true;
    } catch (e) {
      AppLogger.log(
        "Failed to refresh Trakt.tv token:",
        logLevel: LogLevel.error,
      );
      AppLogger.log(e.toString(), logLevel: LogLevel.error);
      return false;
    }
  }
}
