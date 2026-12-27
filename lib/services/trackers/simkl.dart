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

import 'base_tracker.dart';
import 'tracker_account.dart';
import 'tracker_cover.dart';
import 'tracker_response.dart';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:mangayomi/utils/error_toast.dart';
part 'simkl.g.dart';

String simklMediaType(bool isManga) => isManga ? "movies" : "anime";

const simklTrending = 'trending';

Map<String, Object> simklEpisodes(int? lastChapterRead) => {
  if ((lastChapterRead ?? 0) > 0)
    'episodes': [
      for (var i = 1; i <= lastChapterRead!; i++) {'number': i},
    ],
};

@riverpod
class Simkl extends _$Simkl implements BaseTracker {
  final http = MClient.init(reqcopyWith: {'useDartHttpClient': true});
  static const _baseOAuthUrl = 'https://simkl.com/oauth';
  static const _baseApiUrl = 'https://api.simkl.com';
  static final _isDesktop = (Platform.isWindows || Platform.isLinux);
  static final _redirectUri = _isDesktop
      ? 'http://localhost:43824'
      : 'mangayomi://';
  static const _clientId =
      '1e0a52930b1bdface4e30c1a94a44641475f3c80b69a5ea939562153fccffb68';
  static const _clientSecret =
      'aed1dc0fa8b9906c493b87c513b430fde75ea5cdad0087e8d129fbc5d36f9be0';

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
      final oAuth = _buildOAuth(oAuthData, _clientId);
      final username = await _getUserName(oAuth.accessToken!);
      _saveOAuth(username, oAuth);

      return true;
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'simkl');
      return false;
    }
  }

  TrackSearch _entry(Map node, {required bool film}) {
    final id = node['ids']?['simkl_id'] ?? node['ids']?['simkl'];
    return TrackSearch(
      mediaId: id,
      syncId: syncId,
      title: node['title'] ?? '',
      summary: node['overview'] ?? '',
      totalChapter: film ? 1 : node['total_episodes'] ?? node['ep_count'] ?? 0,
      coverUrl: switch (node) {
        {'poster': final String poster} => simklPosterUrl(poster),
        {'fanart': final String fanart} => simklFanartUrl(fanart),
        _ => '',
      },
      score: (node['ratings']?['simkl']?['rating'] as num?)?.toDouble(),
      startDate:
          RegExp('[0-9]{4}')
              .stringMatch('${node['year'] ?? node['release_date']}') ??
          '',
      publishingType: film ? 'movie' : node['anime_type'] ?? 'tv',
      publishingStatus: node['status'],
      trackingUrl: 'https://simkl.com/${simklMediaType(film)}/$id',
    );
  }

  @override
  Future<List<TrackSearch>> ranked(String by, bool isManga) async {
    final type = simklMediaType(isManga);
    final List? found;
    if (by == simklTrending) {
      final url = Uri.https(
        'data.simkl.in',
        '/discover/trending/$type/week_100.json',
        {'client_id': _clientId},
      );
      final response = await http.get(url);
      ensureTrackerAnswered('Simkl', response);
      found = jsonDecode(utf8.decode(response.bodyBytes)) as List?;
    } else {
      final result = await _makeGetRequest(
        Uri.parse('$_baseApiUrl/$type/$by'),
        await _getAccessToken(),
      );
      found = jsonDecode(result.body) as List?;
    }
    return [
      for (final node in found ?? const []) _entry(node as Map, film: isManga),
    ];
  }

  @override
  Future<List<TrackSearch>> listed(TrackStatus status, bool isManga) async {
    final type = simklMediaType(isManga);
    final result = await _makeGetRequest(
      Uri.parse('$_baseApiUrl/sync/all-items/$type/${_simklStatus(status)}'),
      await _getAccessToken(),
    );
    final rows = [
      for (final row
          in (jsonDecode(result.body) as Map?)?[type] as List? ?? const [])
        row as Map,
    ];
    int changed(Map row) =>
        DateTime.tryParse(
          '${row['last_watched_at'] ?? row['added_to_watchlist_at']}',
        )?.millisecondsSinceEpoch ??
        0;
    rows.sort((a, b) => changed(b).compareTo(changed(a)));
    return [
      for (final row in rows)
        // Simkl may return an anime under the show key
        if (row['anime'] ?? row['show'] ?? row['movie'] case final Map node)
          if (isManga)
            _entry(node, film: true)
              ..status = status.name
              ..lastChapterRead = status == TrackStatus.completed ? 1 : 0
          else
            _withProgress(_entry(node, film: false), row)..status = status.name,
    ];
  }

  static TrackSearch _withProgress(TrackSearch entry, Map row) {
    final all = row['total_episodes_count'] as int? ?? 0;
    final toCome = row['not_aired_episodes_count'] as int? ?? 0;
    return entry
      ..lastChapterRead = row['watched_episodes_count'] as int? ?? 0
      ..totalChapter = all
      ..aired = toCome > 0 ? all - toCome : null;
  }

  @override
  Future<Track?> findLibItem(Track track, bool isManga) async {
    final accessToken = await _getAccessToken();
    final url = Uri.parse('$_baseApiUrl/sync/watched/')
        .replace(queryParameters: {"extended": "episodes,specials,counters"});
    final result = await _makePostRequest(url, accessToken, [
      {"simkl": track.mediaId},
    ]);
    ensureTrackerAnswered('Simkl', result);
    final node = (jsonDecode(result.body) as List).first as Map;
    if (node["episodes_total"] is num) {
      track.totalChapter = (node["episodes_total"] as num).toInt();
    }
    if (node["result"] == false || node["result"] == "not_found") return null;
    if (node["list"] is String) {
      track.status = _trackFromSimklStatus(node["list"]);
      if (track.status == TrackStatus.completed &&
          node["last_watched_at"] is String) {
        track.finishedReadingDate = DateTime.tryParse(node["last_watched_at"])
            ?.millisecondsSinceEpoch;
      }
    }
    if (node["episodes_watched"] is num) {
      track.lastChapterRead = (node["episodes_watched"] as num).toInt();
    }
    if (_isMovie(track)) {
      track
        ..totalChapter = 1
        ..lastChapterRead = track.status == TrackStatus.completed ? 1 : 0;
    }
    return track..libraryId = 1;
  }

  @override
  Future<List<TrackSearch>> search(String query, bool isManga) async {
    final accessToken = await _getAccessToken();
    Future<List<TrackSearch>> run(String path, {required bool film}) async {
      final url = Uri.parse('$_baseApiUrl/search/$path').replace(
        queryParameters: {
          'q': query,
          'extended': 'full',
          'clientId': _clientId,
          'limit': '15',
        },
      );
      final result = await _makeGetRequest(url, accessToken);
      final data = jsonDecode(result.body) as List?;
      return [
        for (final node in data ?? const []) _entry(node as Map, film: film),
      ];
    }

    return [
      ...await run('movies', film: true),
      ...await run('anime', film: false),
    ];
  }

  @override
  List<TrackStatus> statusList(bool isManga) => [
    TrackStatus.watching,
    TrackStatus.completed,
    TrackStatus.onHold,
    TrackStatus.dropped,
    TrackStatus.planToWatch,
  ];

  @override
  Future<Track> update(
    Track track,
    bool isManga, {
    Track? before,
    bool rated = false,
  }) async {
    final accessToken = await _getAccessToken();
    final score = track.score ?? 0;
    rated = rated || before == null && score > 0;
    final existRemote = track.libraryId == 1;
    final isMovie = _isMovie(track);
    final url =
        Uri.parse(
          existRemote
              ? "$_baseApiUrl/sync/history"
              : "$_baseApiUrl/sync/add-to-list",
        ).replace(
          queryParameters: {
            'extended': 'full',
            'clientId': _clientId,
            'limit': '15',
          },
        );
    final kind = isMovie ? 'movies' : 'shows';
    final count = track.lastChapterRead ?? 0;
    final watched = before?.lastChapterRead ?? 0;
    if (!isMovie && count < watched) {
      final removed = await _makePostRequest(
        Uri.parse('$_baseApiUrl/sync/history/remove'),
        accessToken,
        {
          kind: [
            {
              'ids': {'simkl': track.mediaId},
              'episodes': [
                for (var i = count + 1; i <= watched; i++) {'number': i},
              ],
            },
          ],
        },
      );
      ensureTrackerUpdateAccepted('Simkl', removed);
    }
    final result = await _makePostRequest(url, accessToken, {
      kind: [
        {
          existRemote ? 'status' : 'to': _simklStatus(track.status),
          if (rated && score > 0) 'rating': score,
          'ids': {'simkl': track.mediaId},
          if (!isMovie) ...simklEpisodes(track.lastChapterRead),
        },
      ],
    });
    ensureTrackerUpdateAccepted('Simkl', result);
    if (rated && score == 0) {
      final removed = await _makePostRequest(
        Uri.parse('$_baseApiUrl/sync/ratings/remove'),
        accessToken,
        {
          kind: [
            {
              'ids': {'simkl': track.mediaId},
            },
          ],
        },
      );
      ensureTrackerUpdateAccepted('Simkl', removed);
    }
    track.libraryId = 1;
    if (result.statusCode == 201) {
      return track;
    }
    final decoded = jsonDecode(result.body);
    final temp = decoded is Map<String, dynamic> ? decoded["added"] : null;
    final data = _extractTrackData(temp?[kind] as List?, track.mediaId);
    return _parseTrack(track, data);
  }

  @override
  Future<void> remove(Track track, bool isManga) async {
    // history/remove with only ids drops the title from the Simkl library
    final response = await _makePostRequest(
      Uri.parse('$_baseApiUrl/sync/history/remove'),
      await _getAccessToken(),
      {
        _isMovie(track) ? 'movies' : 'shows': [
          {
            'ids': {'simkl': track.mediaId},
          },
        ],
      },
    );
    ensureTrackerUpdateAccepted('Simkl', response);
  }

  static bool _isMovie(Track track) =>
      track.trackingUrl?.startsWith('https://simkl.com/movie') ?? false;

  Map<String, dynamic>? _extractTrackData(List? data, int? mediaId) {
    return data?.firstWhereOrNull((e) => e["ids"]?["simkl"] == mediaId);
  }

  Track _parseTrack(Track track, Map<String, dynamic>? data) {
    if (data?["to"] is String) {
      track.status = _trackFromSimklStatus(data!["to"]);
    }
    return track;
  }

  static String _simklStatus(TrackStatus status) => switch (status) {
    TrackStatus.completed => "completed",
    TrackStatus.watching => "watching",
    TrackStatus.onHold => "hold",
    TrackStatus.dropped => "dropped",
    _ => "plantowatch",
  };

  TrackStatus _trackFromSimklStatus(String status) => switch (status) {
    "completed" => TrackStatus.completed,
    "watching" => TrackStatus.watching,
    "hold" => TrackStatus.onHold,
    "dropped" => TrackStatus.dropped,
    _ => TrackStatus.planToWatch,
  };

  Future<String> _getAccessToken() async {
    final track = widgetRef.read(tracksProvider(syncId: syncId));
    final mALOAuth = OAuth.fromJson(
      jsonDecode(track!.oAuth!) as Map<String, dynamic>,
    );
    return mALOAuth.accessToken!;
  }

  OAuth _buildOAuth(Map<String, dynamic> json, String clientId) {
    return OAuth.fromJson(json)..clientId = clientId;
  }

  void _saveOAuth(TrackerAccount user, OAuth oAuth) {
    widgetRef
        .read(tracksProvider(syncId: syncId).notifier)
        .login(
          TrackPreference(
            syncId: syncId,
            username: user.id,
            displayName: user.name,
            avatarUrl: user.avatarUrl,
            prefs: "",
            oAuth: jsonEncode(oAuth.toJson()),
          ),
        );
  }

  Future<TrackerAccount> _getUserName(String accessToken) async {
    final response = await _makeGetRequest(
      Uri.parse('$_baseApiUrl/users/settings'),
      accessToken,
    );
    return simklAccount(jsonDecode(response.body) as Map<String, dynamic>);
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
      Uri.parse('$_baseApiUrl/oauth/token'),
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
        'simkl-api-key': _clientId,
        'Content-Type': 'application/json',
      },
    );
    await _signOutIfRefused(response);
    ensureTrackerAnswered('Simkl', response);
    return response;
  }

  Future<void> _signOutIfRefused(Response response) async {
    if (response.statusCode != 401 ||
        widgetRef.read(tracksProvider(syncId: syncId)) == null) {
      return;
    }
    await widgetRef
        .read(tracksProvider(syncId: syncId).notifier)
        .expired('Simkl');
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
        'simkl-api-key': _clientId,
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    );
    await _signOutIfRefused(response);
    return response;
  }

  @override
  String displayScore(int score) {
    throw UnimplementedError();
  }

  @override
  (int, int) getScoreValue() {
    throw UnimplementedError();
  }

  @override
  Future<bool> checkRefresh() async => true;
}
