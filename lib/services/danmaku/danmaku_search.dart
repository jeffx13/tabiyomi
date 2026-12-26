import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/danmaku.dart';
import 'package:mangayomi/services/danmaku/bangumi_data.dart';
import 'package:mangayomi/services/danmaku/bilibili_danmaku.dart';
import 'package:mangayomi/services/danmaku/danmaku_match.dart';
import 'package:mangayomi/services/danmaku/danmaku_names.dart';
import 'package:mangayomi/services/danmaku/danmaku_platform.dart';
import 'package:mangayomi/services/danmaku/iqiyi_danmaku.dart';
import 'package:mangayomi/services/danmaku/iqiyi_index.dart';
import 'package:mangayomi/services/danmaku/mango_danmaku.dart';
import 'package:mangayomi/services/danmaku/tencent_danmaku.dart';
import 'package:mangayomi/services/danmaku/youku_danmaku.dart';
import 'package:mangayomi/services/episode_query.dart';
import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/series_memory.dart';
import 'package:mangayomi/services/show_kind.dart';
import 'package:mangayomi/utils/log/logger.dart';

enum DanmakuState { searching, found, unsure, notFound, refused, unreachable }

class _Candidate {
  _Candidate(this.show, {this.far = 0, this.doubt, this.unlike = false});

  final DanmakuShow show;

  final int far;

  final DanmakuDoubt? doubt;

  final bool unlike;
  List<DanmakuEpisode>? list;
}

class DanmakuResult {
  DanmakuResult(this.site);

  final DanmakuSite site;
  DanmakuState state = DanmakuState.searching;

  DanmakuDoubt? doubt;
  DanmakuShow? show;
  DanmakuEpisode? episode;

  int seconds = 0;

  bool remembered = false, picked = false;

  bool on = true;
  String? error;
  int _offset = 0;

  int _lacks = 0;

  List<_Candidate> _candidates = const [];

  bool _halfAsked = false;

  int _turn = 0, _again = 0;

  List<DanmakuPart> _parts = const [];
  final _loaded = <int, List<Danmaku>>{};
  final _fetching = <int>{};
  final _failed = <int, int>{};

  final _away = <int>{};

  int get count => _loaded.values.fold(0, (sum, list) => sum + list.length);
  bool get loading => state == DanmakuState.searching || _fetching.isNotEmpty;

  bool get _shown => on && state == DanmakuState.found;

  void _clear() {
    _parts = const [];
    _loaded.clear();
    _fetching.clear();
    _failed.clear();
    _away.clear();
  }
}

class DanmakuSearch extends ChangeNotifier {
  DanmakuSearch({
    required Future<EpisodeQuery> Function() query,
    List<DanmakuPlatform>? platforms,
    ServiceNet? net,
    BangumiData? anime,
    DateTime Function()? now,
  }) : this._(query, net ?? ServiceNet(), platforms, anime, now);

  DanmakuSearch._(
    this._ask,
    this._net,
    List<DanmakuPlatform>? platforms,
    BangumiData? anime,
    DateTime Function()? now,
  ) : platforms = platforms ?? _sites(_net, IqiyiIndex(_net)),
      _anime = anime ?? BangumiData(_net),
      _now = now ?? DateTime.now;

  static List<DanmakuPlatform> _sites(ServiceNet net, IqiyiIndex index) => [
    BilibiliDanmaku(net),
    TencentDanmaku(net, index),
    IqiyiDanmaku(net, index),
    MangoDanmaku(net, index),
    YoukuDanmaku(net),
  ];

  static const _kind = 'danmaku';
  static const _ofSeason = ['sites', 'name', 'shift'];
  static const _ahead = 600;
  static const _atOnce = 6;

  static const _shows = 4;
  static const _missKept = Duration(days: 1);

  final Future<EpisodeQuery> Function() _ask;
  final ServiceNet _net;
  final List<DanmakuPlatform> platforms;
  final BangumiData _anime;
  final DateTime Function() _now;

  late final Future<EpisodeQuery> _query = _ask();
  Future<void>? _started;
  Future<AnimeNames?>? _animeNames;
  final _results = <DanmakuSite, DanmakuResult>{};
  Map<String, dynamic> _memory = {};
  EpisodeQuery? _asked;
  int _position = 0, _videoSeconds = 0;
  bool _disposed = false, _drawn = false;
  Timer? _later;
  List<Danmaku>? _comments;
  bool _partFailed = false;

  bool get cutShort =>
      _partFailed || results.any((r) => r.state == DanmakuState.unreachable);

  bool get incomplete =>
      cutShort || results.any((r) => r.state == DanmakuState.refused);

  List<DanmakuResult> get results => [
    for (final platform in platforms) ?_results[platform.site],
  ];

  bool get started => _started != null;
  bool get searching =>
      _started != null &&
      (_results.isEmpty ||
          _results.values.any((r) => r.state == DanmakuState.searching));

  String get name =>
      _memory['name'] as String? ??
      _searchedAs ??
      results.map((r) => r.show?.title).nonNulls.firstOrNull ??
      _asked?.title ??
      '';
  String? _searchedAs;

  int? get episode => _asked?.episode;
  bool get film => _asked?.film ?? false;

  bool get anIssue => _asked?.issue != null;

  int get videoSeconds => _videoSeconds;

  List<Danmaku> get comments => _comments ??= [
    for (final result in results)
      if (result._shown)
        for (final list in result._loaded.values) ...list,
  ];

  bool get ownOn => _memory['own'] != false;
  set ownOn(bool on) => _choose(() => _memory['own'] = on);

  /// Wait for the stored memory, or the choice gets lost
  void _choose(void Function() change) {
    void apply() {
      _refresh();
      change();
      _keep();
      _changed(now: true);
    }

    if (_asked != null) return apply();
    unawaited(
      _query.then((q) {
        if (_disposed) return;
        _read(q);
        apply();
      }),
    );
  }

  Future<bool> chosen() async {
    final q = await _query;
    if (_disposed) return false;
    _read(q);
    final sites = _memory['sites'] as Map? ?? const {};
    return !ownOn ||
        sites.entries.any(
          (e) => (e.value as Map)['picked'] == true && !_off.contains(e.key),
        );
  }

  Future<void> warmUp({bool connect = true}) async {
    final q = await _query;
    if (_disposed) return;
    _read(q);
    _changed(now: true);
    if (!connect) return;
    final sites = _memory['sites'] as Map? ?? const {};
    await Future.wait([
      for (final platform in platforms)
        if (sites.isEmpty ||
            (sites[platform.site.name] as Map?)?['show'] != null)
          for (final host in platform.hosts) _net.warm(host),
    ]);
  }

  Future<void> start() => _started ??= _run();

  Future<void> _run() async {
    final q = await _query;
    if (q.title.isEmpty || _disposed) return;
    _read(q);
    for (final platform in platforms) {
      _results[platform.site] = DanmakuResult(platform.site)
        ..on = !_off.contains(platform.site.name);
    }
    _changed(now: true);
    await Future.wait([for (final platform in platforms) _find(platform)]);
    _changed(now: true);
  }

  void _read(EpisodeQuery q) {
    _asked = q;
    _refresh();
    _asked = q.shifted((_memory['shift'] as num?)?.toInt() ?? 0);
  }

  /// The player and a download may both write this, read it again
  void _refresh() {
    final season = _asked?.season;
    final series = _asked?.seriesId;
    if (series == null) return;
    _memory = {...?SeriesMemory.read(series, _kind)};
    if (_memory['season'] == season) return;
    // Seasons are separate shows, keep the old pick under its season
    final aside = {...?(_memory['seasons'] as Map?)?.cast<String, dynamic>()};
    if (_memory['season'] case final num left) {
      aside['${left.toInt()}'] = {
        for (final key in _ofSeason) key: ?_memory[key],
      };
    }
    _ofSeason.forEach(_memory.remove);
    _memory
      ..addAll({...?(aside.remove('$season') as Map?)?.cast<String, dynamic>()})
      ..['season'] = season
      ..['seasons'] = aside;
  }

  void _keep() {
    if (_asked?.seriesId case final series?) {
      SeriesMemory.write(series, _kind, _memory);
    }
  }

  Set<String> get _off => {...?(_memory['off'] as List?)?.cast<String>()};

  void _rememberSite(
    DanmakuSite site,
    Map<String, dynamic>? entry, {
    bool byHand = false,
  }) {
    if (entry != null && episode == null && !film && !anIssue) return;
    _refresh();
    final sites = {...?(_memory['sites'] as Map?)?.cast<String, dynamic>()};
    final picked = (sites[site.name] as Map?)?['picked'] == true;
    if (picked && !byHand && entry?['picked'] != true) return;
    entry == null ? sites.remove(site.name) : sites[site.name] = entry;
    _memory['sites'] = sites;
    _keep();
  }

  Future<AnimeNames?> _names(EpisodeQuery q) => _animeNames ??= _anime
      .find(
        names: q.names,
        season: q.season,
        malId: q.malId,
        aniListId: q.aniListId,
      )
      .timeout(const Duration(seconds: 4))
      .then<AnimeNames?>(
        (names) => names,
        onError: (Object error) {
          _lookupFailed = true;
          AppLogger.log('[danmaku] bangumi-data: $error');
          return null;
        },
      );

  bool _lookupFailed = false, _unnamed = false;

  void _forgetFailedLookups() {
    if (!_lookupFailed) return;
    _animeNames = _fromBangumi = null;
    _lookupFailed = _unnamed = false;
  }

  Future<DanmakuWanted> _wanted(EpisodeQuery q) async {
    final typed = _memory['name'] as String?;
    final names = [?typed, ...q.names];
    if (!names.any(isChineseName)) {
      final chinese = (await _names(q))?.chinese ?? await _bangumiName(q);
      if (chinese != null) names.insert(0, chinese);
      _unnamed = chinese == null && _lookupFailed;
    }
    final wanted = DanmakuWanted(
      names,
      q.season,
      film: q.film,
      typed: typed,
      year: q.issue?.fullDay?.year,
      beside: q.issue?.usual ?? false ? q.issue!.kind : '',
    );
    _searchedAs = wanted.query;
    return wanted;
  }

  Future<String?>? _fromBangumi;

  Future<String?> _bangumiName(EpisodeQuery q) => _fromBangumi ??= () async {
    try {
      final j = await _net.json(
        Uri.parse('https://api.bgm.tv/v0/search/subjects?limit=5'),
        method: 'POST',
        body: {
          'keyword': q.title,
          'filter': {
            'type': [2],
          },
        },
        within: const Duration(seconds: 3),
      );
      final wanted = DanmakuWanted(q.names, q.season);
      for (final r in j['data'] as List? ?? const []) {
        final chinese = '${r['name_cn'] ?? ''}';
        if (chinese.isNotEmpty &&
            wanted.judge('${r['name']}') == (true, null)) {
          return chinese;
        }
      }
    } on ServiceFailure catch (e) {
      _lookupFailed = true;
      AppLogger.log('[danmaku] Bangumi: $e');
    }
    return null;
  }();

  DanmakuPlace? _placeIn(_Candidate one, DanmakuResult result) => placeOf(
    one.list ?? const [],
    _asked!,
    show: one.show,
    doubt: one.doubt,
    unlike: one.unlike,
    seconds: _videoSeconds,
    offset: result._offset,
  );

  Future<List<_Candidate>> _candidatesOf(
    DanmakuPlatform platform,
    DanmakuResult result,
    DanmakuWanted wanted,
    EpisodeQuery q,
  ) async {
    result._halfAsked = false;
    final anime =
        wanted.typed == null && (q.kind == null || q.kind == ShowKind.anime);
    Future<_Candidate?> byId() async {
      if (platform is! BilibiliDanmaku || !anime) return null;
      final id = (await _names(q))?.bilibili;
      final show = id == null ? null : await platform.byMediaId(id);
      return show == null ? null : _Candidate(show);
    }

    if (platform is BilibiliDanmaku && (q.malId ?? q.aniListId) != null) {
      if (await byId() case final one?) return [one];
    }
    final shows = <String, DanmakuShow>{};
    var found = <_Candidate>[];
    bool sure() => found.any((one) => one.doubt == null && !one.unlike);
    void rate(DanmakuWanted wanted) => found = [
      for (final show in shows.values)
        if (wanted.rate(show.title, year: show.year) case (
          far: final int far,
          :final doubt,
        ))
          if (holdsAsked(q, show.isA) case final kind?)
            _Candidate(
              show,
              far: far + (kind ? 0 : 5),
              doubt: doubt,
              unlike: !kind,
            ),
    ];
    Future<void> ask(DanmakuWanted wanted, Iterable<String> names) async {
      for (final name in names) {
        for (final search in [
          platform.search,
          (String name) => _beside(platform, name, result),
        ]) {
          for (final show in await search(name)) {
            shows.putIfAbsent(show.id, () => show);
          }
          rate(wanted);
          if (sure()) return;
        }
      }
    }

    await ask(wanted, [wanted.query, ?wanted.plainQuery]);
    if (!sure()) {
      if (await byId() case final one?) return [one, ...found];
      final others = anime ? (await _names(q))?.others ?? const [] : const [];
      if (others.isNotEmpty) {
        final also = wanted.calledAlso([...others]);
        rate(also);
        if (!sure()) {
          await ask(also, others.take(2).map((name) => also.queryFor(name)));
        }
      }
    }
    return (found.indexed.toList()..sort((a, b) {
          final by = a.$2.far - b.$2.far;
          return by != 0 ? by : a.$1 - b.$1;
        }))
        .map((one) => one.$2)
        .toList();
  }

  Future<List<DanmakuShow>> _beside(
    DanmakuPlatform platform,
    String name, [
    DanmakuResult? result,
  ]) async {
    try {
      return await platform
          .searchBeside(name)
          .timeout(const Duration(seconds: 4));
    } catch (error) {
      AppLogger.log('[danmaku] beside ${platform.site.label}: $error');
      result?._halfAsked = true;
      return const [];
    }
  }

  Future<(_Candidate, DanmakuPlace)?> _look(
    DanmakuPlatform platform,
    DanmakuResult result,
  ) async {
    final q = _asked!;
    final byNumber = q.issue == null && !q.film;
    var looked = 0;
    for (final one in result._candidates) {
      if (looked == _shows || byNumber && one.doubt != null && looked > 0) {
        break;
      }
      looked++;
      if (one.list == null) {
        final number = one.show.isA == ShowKind.variety ? null : q.episode;
        one.list = await platform.episodes(
          one.show,
          around: q.film || number == null ? null : number + result._offset,
          issue: q.issue,
        );
        if (_replaced(result)) return null;
      }
      var place = _placeIn(one, result);
      for (final more in [
        if (!result.remembered) platform.measured,
        (DanmakuEpisode e) => _framed(platform, one.show, e),
      ]) {
        final episode = place?.episode;
        if (episode == null) break;
        final told = await more(episode);
        if (_replaced(result)) return null;
        if (identical(told, episode)) continue;
        one.list = [
          for (final e in one.list!) identical(e, episode) ? told : e,
        ];
        place = _placeIn(one, result);
      }
      if (place != null && place.doubt == null) break;
    }
    return _best(result);
  }

  Future<DanmakuEpisode> _framed(
    DanmakuPlatform platform,
    DanmakuShow show,
    DanmakuEpisode episode,
  ) async {
    if (!mayBeCut(episode, _videoSeconds)) return episode;
    try {
      return await platform.framed(show, episode);
    } catch (error) {
      AppLogger.log('[danmaku] ${platform.site.label}: $error');
      return episode;
    }
  }

  (_Candidate, DanmakuPlace)? _best(DanmakuResult result) {
    (_Candidate, DanmakuPlace)? unsure;
    for (final one in result._candidates) {
      final place = _placeIn(one, result);
      if (place == null) continue;
      if (place.doubt == null) return (one, place);
      unsure ??= (one, place);
    }
    return unsure;
  }

  Future<void> _find(DanmakuPlatform platform) async {
    final site = platform.site;
    final result = _results[site]!;
    try {
      final kept = (_memory['sites'] as Map?)?[site.name] as Map?;
      if (kept?['show'] case final Map saved) {
        result
          .._offset = (kept!['offset'] as num?)?.toInt() ?? 0
          .._candidates = [_Candidate(DanmakuShow.fromJson(site, saved))]
          ..remembered = true
          ..picked = kept['picked'] == true;
      } else if (kept?['none'] case final int at
          when _now().millisecondsSinceEpoch - at < _missKept.inMilliseconds) {
        result
          ..remembered = true
          ..state = DanmakuState.notFound;
        return _changed();
      }
      await _settle(platform, result);
    } catch (error) {
      _failed(result, error);
    }
  }

  void _failed(DanmakuResult result, Object error) {
    if (_replaced(result)) return;
    final failure = ServiceFailure.of(error);
    AppLogger.log('[danmaku] ${result.site.label}: $failure');
    result
      ..state = failure.unreached
          ? DanmakuState.unreachable
          : DanmakuState.refused
      ..error = '$failure';
    _changed();
  }

  Future<void> _settle(DanmakuPlatform platform, DanmakuResult result) async {
    final turn = ++result._turn;
    bool over() => _replaced(result) || turn != result._turn;
    final q = _asked!;
    final kept = result.remembered;
    var found = result._candidates.isEmpty
        ? null
        : await _look(platform, result);
    if (over()) return;
    final stays = result.picked && !anIssue;
    final sure = found != null && found.$2.doubt == null;
    if (kept ? !sure && !stays : result._candidates.isEmpty) {
      result
        ..remembered = false
        ..picked = false
        .._offset = 0;
      final wanted = await _wanted(q);
      final candidates = await _candidatesOf(platform, result, wanted, q);
      if (over()) return;
      result._candidates = candidates;
      found = await _look(platform, result);
      if (over()) return;
      if (candidates.isEmpty && !kept && !_unnamed && !result._halfAsked) {
        _rememberSite(platform.site, {'none': _now().millisecondsSinceEpoch});
      }
    }
    if (found == null) {
      result.state = DanmakuState.notFound;
      return _changed();
    }
    final (one, place) = found;
    if (result.picked &&
        result._parts.isNotEmpty &&
        result.episode?.id == place.episode.id &&
        result._lacks == place.lacks) {
      result.state = DanmakuState.found;
      return _changed();
    }
    result._lacks = place.lacks;
    await _take(platform, result, one.show, place.episode, place.doubt);
  }

  bool _replaced(DanmakuResult result) =>
      _disposed || !identical(_results[result.site], result);

  Future<void> _take(
    DanmakuPlatform platform,
    DanmakuResult result,
    DanmakuShow show,
    DanmakuEpisode episode,
    DanmakuDoubt? doubt,
  ) async {
    result
      ..show = show
      ..episode = episode
      ..seconds = episode.seconds
      ..doubt = result.picked ? null : doubt;
    if (result.doubt != null) {
      result
        ..state = DanmakuState.unsure
        .._clear();
      return _changed();
    }
    if (await _load(platform, result)) _remember(result);
  }

  void _remember(DanmakuResult result) => _rememberSite(result.site, {
    'show': result.show!.toJson(),
    if (result._offset != 0) 'offset': result._offset,
    if (result.picked) 'picked': true,
  });

  Future<bool> _load(DanmakuPlatform platform, DanmakuResult result) async {
    result._clear();
    final turn = result._turn;
    final length = result.seconds > 0
        ? result.seconds
        : _videoSeconds > 0
        ? _videoSeconds
        : 1500;
    final parts = await platform.parts(result.show!, result.episode!, length);
    if (_replaced(result) || turn != result._turn) return false;
    result
      .._parts = parts
      ..state = DanmakuState.found;
    _pump(result);
    _changed();
    return true;
  }

  void playingAt(Duration position) {
    final seconds = position.inSeconds;
    final moved = seconds ~/ 20 != _position ~/ 20;
    _position = seconds;
    if (!moved) return;
    for (final platform in platforms) {
      final result = _results[platform.site];
      if (result == null) continue;
      if (result.state == DanmakuState.unreachable && result._again++ < 2) {
        result.state = DanmakuState.searching;
        _forgetFailedLookups();
        unawaited(_find(platform));
        continue;
      }
      result._away.forEach(result._failed.remove);
      result._away.clear();
      _pump(result);
    }
  }

  set videoLength(Duration length) {
    if (length.inSeconds == _videoSeconds) return;
    _videoSeconds = length.inSeconds;
    for (final platform in platforms) {
      final result = _results[platform.site];
      if (result == null || result._candidates.isEmpty) continue;
      final had = result.state == DanmakuState.found;
      if (!had &&
          result.state != DanmakuState.unsure &&
          result.state != DanmakuState.notFound) {
        continue;
      }
      final best = _best(result);
      if (had &&
          best != null &&
          best.$2.doubt == null &&
          best.$2.episode.id == result.episode?.id &&
          best.$2.lacks == result._lacks) {
        continue;
      }
      result.state = DanmakuState.searching;
      if (had && !result.picked) {
        result._clear();
        _rememberSite(platform.site, null);
      }
      _changed(now: had);
      unawaited(
        _settle(
          platform,
          result,
        ).catchError((Object error) => _failed(result, error)),
      );
    }
  }

  void _pump(DanmakuResult result) {
    if (_disposed || !result._shown) return;
    final now = _position + result._lacks;
    for (var i = 0; i < result._parts.length; i++) {
      if (result._fetching.length >= _atOnce) return;
      final part = result._parts[i];
      if (part.to <= now || part.from > now + _ahead) continue;
      if (result._loaded.containsKey(i) ||
          result._fetching.contains(i) ||
          (result._failed[i] ?? 0) > 1) {
        continue;
      }
      unawaited(_fetch(result, i));
    }
  }

  static List<Danmaku> _placed(List<Danmaku> comments, int lacks) => lacks == 0
      ? comments
      : [
          for (final one in comments)
            if (one.time >= lacks) one.at(one.time - lacks),
        ];

  Future<void> _fetch(DanmakuResult result, int index) async {
    final parts = result._parts;
    result._fetching.add(index);
    try {
      final comments = await parts[index].fetch();
      if (_disposed || !identical(parts, result._parts)) return;
      result._loaded[index] = _placed(comments, result._lacks);
      _changed();
    } catch (error) {
      if (_disposed || !identical(parts, result._parts)) return;
      final failure = ServiceFailure.of(error);
      AppLogger.log('[danmaku] ${result.site.label} part $index: $failure');
      result
        .._failed[index] = (result._failed[index] ?? 0) + 1
        ..error = '$failure';
      if (failure.unreached) result._away.add(index);
      if (result._loaded.isEmpty &&
          result._fetching.length == 1 &&
          failure.trouble == ServiceTrouble.refused) {
        result.state = DanmakuState.refused;
      }
      _changed();
    } finally {
      if (identical(parts, result._parts)) {
        result._fetching.remove(index);
        _pump(result);
        if (result._fetching.isEmpty) _changed();
      }
    }
  }

  void _changed({bool now = false}) {
    _comments = null;
    if (_disposed) return;
    final first = !_drawn && _results.values.any((r) => r._loaded.isNotEmpty);
    if (now || first) {
      _drawn |= first;
      _later?.cancel();
      _later = null;
      return notifyListeners();
    }
    _later ??= Timer(const Duration(milliseconds: 300), () {
      _later = null;
      if (!_disposed) notifyListeners();
    });
  }

  DanmakuPlatform _platform(DanmakuSite site) =>
      platforms.firstWhere((p) => p.site == site);

  void setOn(DanmakuSite site, bool on) => _choose(() {
    final off = _off;
    on ? off.remove(site.name) : off.add(site.name);
    _memory['off'] = off.toList();
    if (_results[site] case final result?) {
      result.on = on;
      _pump(result);
    }
  });

  Future<void> use(DanmakuSite site) async {
    final result = _results[site];
    if (result?.show == null || result?.episode == null) return;
    await pick(result!.show!, result.episode!);
  }

  Future<void> _rows() async {
    unawaited(start());
    final q = await _query;
    if (_asked == null) _read(q);
  }

  Future<void> retry(DanmakuSite site) async {
    await _rows();
    _forgetFailedLookups();
    _results[site] = DanmakuResult(site)..on = !_off.contains(site.name);
    if ((_memory['sites'] as Map?)?[site.name] case {'none': _}) {
      _rememberSite(site, null);
    }
    _changed(now: true);
    await _find(_platform(site));
  }

  Future<void> searchAs(String name) => _askAnew(() {
    name.trim().isEmpty
        ? _memory.remove('name')
        : _memory['name'] = name.trim();
    _searchedAs = null;
  });

  Future<void> askFor(int number) async {
    final own = (await _query).episode;
    if (own == null) return;
    await _askAnew(() {
      number == own ? _memory.remove('shift') : _memory['shift'] = number - own;
    });
  }

  Future<void> _askAnew(void Function() change) async {
    final q = await _query;
    if (_disposed) return;
    _read(q);
    change();
    _memory.remove('sites');
    _forgetFailedLookups();
    _keep();
    _read(q);
    if (!started) return start();
    for (final platform in platforms) {
      _results[platform.site] = DanmakuResult(platform.site)
        ..on = !_off.contains(platform.site.name);
    }
    _changed(now: true);
    await Future.wait([for (final platform in platforms) _find(platform)]);
    _changed(now: true);
  }

  Future<List<DanmakuShow>> shows(DanmakuSite site, String title) async {
    final platform = _platform(site);
    final beside = _beside(platform, title);
    final own = await platform.search(title);
    final ids = {for (final show in own) show.id};
    return [
      ...own,
      for (final show in await beside)
        if (ids.add(show.id)) show,
    ];
  }

  Future<List<DanmakuEpisode>> episodesOf(DanmakuShow show) async {
    await _rows();
    final q = _asked;
    return _platform(show.site).episodes(
      show,
      around: show.isA == ShowKind.variety ? null : q?.episode,
      issue: q?.issue,
    );
  }

  DanmakuEpisode? fitting(DanmakuShow show, List<DanmakuEpisode> episodes) {
    if (_asked == null) return null;
    final place = placeOf(
      episodes,
      _asked!,
      show: show,
      seconds: _videoSeconds,
    );
    return place?.doubt == DanmakuDoubt.issue ? null : place?.episode;
  }

  Future<void> pick(
    DanmakuShow show,
    DanmakuEpisode episode, {
    String? typed,
  }) async {
    await _rows();
    final number = _asked!.episode, theirs = episode.number;
    final platform = _platform(show.site);
    final result = DanmakuResult(show.site)
      ..picked = true
      ..on = true
      .._offset = number == null || theirs == null ? 0 : theirs - number;
    _results[show.site] = result;
    _choose(() {
      if (typed != null && typed.trim().isNotEmpty) {
        _memory['name'] = typed.trim();
      }
      _memory['off'] = (_off..remove(show.site.name)).toList();
    });
    try {
      final framed = await _framed(platform, show, episode);
      if (_replaced(result)) return;
      result._lacks = lacksOf(framed, _videoSeconds);
      await _take(platform, result, show, framed, null);
    } catch (error) {
      result
        ..state = DanmakuState.refused
        ..error = '$error';
    }
    _changed(now: true);
  }

  Future<void> forget(DanmakuSite site) async {
    await _rows();
    _rememberSite(site, null, byHand: true);
    await retry(site);
  }

  Future<List<Danmaku>> everything() async {
    await start();
    await Future.wait([
      for (final result in _results.values.where((r) => r._shown))
        () async {
          var next = 0;
          Future<void> worker() async {
            while (next < result._parts.length) {
              final i = next++;
              if (result._loaded.containsKey(i)) continue;
              for (var again = false; ; again = true) {
                try {
                  result._loaded[i] = _placed(
                    await result._parts[i].fetch(),
                    result._lacks,
                  );
                  break;
                } catch (error) {
                  AppLogger.log('[danmaku] ${result.site.label}: $error');
                  if (again) {
                    _partFailed = true;
                    break;
                  }
                }
              }
            }
          }

          await Future.wait([for (var i = 0; i < _atOnce; i++) worker()]);
        }(),
    ]);
    _comments = null;
    return [...comments]..sort((a, b) => a.time.compareTo(b.time));
  }

  @override
  void dispose() {
    _disposed = true;
    _later?.cancel();
    super.dispose();
  }
}
