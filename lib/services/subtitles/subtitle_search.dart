import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mangayomi/services/danmaku/bangumi_data.dart';
import 'package:mangayomi/services/danmaku/danmaku_names.dart';
import 'package:mangayomi/services/episode_query.dart';
import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/series_memory.dart';
import 'package:mangayomi/services/subtitles/assrt_source.dart';
import 'package:mangayomi/services/subtitles/cinemeta.dart';
import 'package:mangayomi/services/subtitles/gestdown_source.dart';
import 'package:mangayomi/services/subtitles/jimaku_source.dart';
import 'package:mangayomi/services/subtitles/kitsunekko_source.dart';
import 'package:mangayomi/services/subtitles/opensubtitles_source.dart';
import 'package:mangayomi/services/subtitles/picked_title.dart';
import 'package:mangayomi/services/subtitles/subdl_source.dart';
import 'package:mangayomi/services/subtitles/subhd_source.dart';
import 'package:mangayomi/services/subtitles/subtitle_fit.dart';
import 'package:mangayomi/services/subtitles/subtitle_keys.dart';
import 'package:mangayomi/services/subtitles/subtitle_lines.dart';
import 'package:mangayomi/services/subtitles/subtitle_names.dart';
import 'package:mangayomi/services/subtitles/subtitle_options.dart';
import 'package:mangayomi/services/subtitles/subtitle_ranking.dart';
import 'package:mangayomi/services/subtitles/subtitle_source.dart';
import 'package:mangayomi/services/subtitles/subtitle_text.dart';
import 'package:mangayomi/services/subtitles/xunlei_source.dart';
import 'package:mangayomi/src/rust/api/rar.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/text_decoder.dart';
import 'package:mangayomi/utils/whole_file.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum SubtitleSourceState { searching, done, failed, needsKey, off }

class SubtitleSourceStatus {
  SubtitleSourceStatus(this.source, this.state);
  final SubtitleSourceId source;
  SubtitleSourceState state;

  int count = 0;
  ServiceFailure? failure;
}

typedef SubtitleFile = ({
  String path,
  String language,
  String title,
  SubtitleHit hit,
  List<SubtitleLine> lines,

  bool timedAnew,
});

const _fewestLines = 12;

class SubtitleSearch extends ChangeNotifier {
  SubtitleSearch({
    required EpisodeQuery episode,
    EpisodeQuery? playing,
    this.length,
    this.imdb,
    List<String>? languages,
    List<SubtitleSource>? sources,
    ServiceNet? net,
    Future<Directory> Function()? cache,
    RarReader? rar,
    SubtitleOptions? options,
    Future<String> Function(SubtitleSourceId)? keyOf,
  }) : playing = playing ?? episode,
       episode = playing == null
           ? pickedTitleOf(episode)?.episode ?? episode
           : episode,
       options = options ?? SubtitleOptions.read(),
       _given = sources,
       _net = net ?? ServiceNet(),
       _cache = cache ?? getApplicationCacheDirectory,
       _rar = rar ?? _appRar,
       _keyOf = keyOf ?? SubtitleKeys.read {
    this.languages = languages ?? this.options.languages;
  }

  static Future<List<SubtitleBytes>> _appRar(String path) async => [
    for (final file in await extractRarSubtitles(archivePath: path))
      (name: file.name, bytes: file.bytes),
  ];

  static const _kind = 'subtitles';
  static const _missKept = Duration(minutes: 30);

  final EpisodeQuery episode, playing;
  final Duration? length;

  final String? imdb;
  SubtitleOptions options;
  late final List<String> languages;

  final List<SubtitleSource>? _given;
  final ServiceNet _net;
  final Future<Directory> Function() _cache;
  final RarReader? _rar;
  final Future<String> Function(SubtitleSourceId) _keyOf;

  Future<List<SubtitleLine>> Function()? ownLines;

  Future<Uri?> Function(SubtitleHit hit)? openPage;

  final List<SubtitleHit> hits = [];
  final List<SubtitleSourceStatus> sources = [];

  final _keys = <String>{};
  SubtitleAsk? _asked;
  var _built = const <SubtitleSource>[];

  String? _named;
  bool _frozen = false, _disposed = false;

  bool _unreached = false;
  Future<void>? _searching;

  bool get searching =>
      sources.any((s) => s.state == SubtitleSourceState.searching);

  Map<String, dynamic> get _memory => switch (episode.seriesId) {
    final series? => {...?SeriesMemory.read(series, _kind)},
    null => {},
  };

  void _keep(Map<String, dynamic> memory) {
    if (episode.seriesId case final series?) {
      SeriesMemory.write(series, _kind, memory);
    }
  }

  CinemetaTitle? get show => switch (pickedTitleOf(playing)) {
    (:final imdb, :final title, film: _, episode: _) => CinemetaTitle(
      imdb: imdb,
      name: title,
      film: episode.film,
    ),
    null => null,
  };

  void freeze() => _frozen = true;

  Future<ShowIds> _ids() async {
    final names = {...episode.names};
    final memory = _memory;
    final kept = imdb == null && memory['season'] == playing.season;
    var id = imdb ?? (kept ? memory['imdb'] as String? : null);
    _named = imdb != null ? episode.title : null;
    if (kept && id != null) {
      if (memory['title'] case final String title) {
        names.add(_named = title);
      }
    }
    ServiceFailure? trouble;
    if (id == null) {
      try {
        if (await Cinemeta(_net).find(episode) case final title?) {
          id = title.imdb;
          names.add(_named = title.name);
        }
      } catch (e) {
        trouble = ServiceFailure.of(e);
        AppLogger.log('[subtitles] Cinemeta: $trouble');
      }
    }
    return (imdb: id, names: names.toList(), trouble: trouble);
  }

  Future<String?> _chinese(Future<ShowIds> ids) async {
    for (final name in (await ids).names) {
      if (isChineseName(name)) return name;
    }
    if (episode.malId == null && episode.aniListId == null) return null;
    try {
      final found = await BangumiData(_net)
          .find(
            names: episode.names,
            season: episode.season,
            malId: episode.malId,
            aniListId: episode.aniListId,
          )
          .timeout(const Duration(seconds: 6));
      return found?.chinese;
    } catch (e) {
      AppLogger.log('[subtitles] no Chinese name: $e');
      return null;
    }
  }

  Future<List<SubtitleSource>> _sources() async {
    if (_given case final given?) return given;
    final keys = {for (final id in SubtitleKeys.sources) id: await _keyOf(id)};
    final all = <SubtitleSource?>[
      OpenSubtitlesSource(_net),
      XunleiSource(_net),
      GestdownSource(_net),
      if (languages.contains('ja')) KitsunekkoSource(_net, directory: _cache),
      if (languages.any((language) => language.startsWith('zh')))
        SubhdSource(_net),
      if (keys[SubtitleSourceId.jimaku]!.isNotEmpty && languages.contains('ja'))
        JimakuSource(_net, keys[SubtitleSourceId.jimaku]!),
      if (keys[SubtitleSourceId.assrt]!.isNotEmpty)
        AssrtSource(_net, keys[SubtitleSourceId.assrt]!),
      if (keys[SubtitleSourceId.subdl]!.isNotEmpty)
        SubdlSource(_net, keys[SubtitleSourceId.subdl]!),
    ];
    for (final id in SubtitleKeys.sources) {
      if (keys[id]!.isEmpty) {
        sources.add(SubtitleSourceStatus(id, SubtitleSourceState.needsKey));
      }
    }
    return all.nonNulls.toList();
  }

  Future<void> search() => _searching = _search();

  Future<void> _search() async {
    hits.clear();
    sources.clear();
    _keys.clear();
    _frozen = _unreached = false;
    final asked = _built = await _sources();
    final ask = _asked = SubtitleAsk(
      episode: episode,
      languages: languages,
      ids: _ids,
      chinese: _chinese,
      length: length,
    );
    final on = <SubtitleSource>[];
    for (final source in asked) {
      final off = options.off.contains(source.id);
      sources.add(
        SubtitleSourceStatus(
          source.id,
          off ? SubtitleSourceState.off : SubtitleSourceState.searching,
        ),
      );
      if (!off) on.add(source);
    }
    _changed();
    await Future.wait([for (final source in on) _from(source, ask)]);
  }

  Future<void> retry(SubtitleSourceId id) async {
    final ask = _asked;
    final source = _built.where((s) => s.id == id).firstOrNull;
    if (ask == null || source == null) return;
    _drop(id, SubtitleSourceState.searching);
    await _from(source, ask);
  }

  Future<void> setOn(SubtitleSourceId id, bool on) async {
    options = options.copyWith(
      off: on ? ({...options.off}..remove(id)) : {...options.off, id},
    );
    unawaited(options.save());
    if (on) return retry(id);
    _drop(id, SubtitleSourceState.off);
  }

  final _runs = <SubtitleSourceId, Object>{};

  void _drop(SubtitleSourceId id, SubtitleSourceState state) {
    _runs.remove(id);
    hits.removeWhere((hit) => hit.source == id);
    _keys.removeWhere((key) => key.startsWith('${id.name} '));
    for (final status in sources) {
      if (status.source != id) continue;
      status
        ..state = state
        ..count = 0
        ..failure = null;
    }
    _changed();
  }

  Future<List<SubtitleHit>> _within(SubtitleSource source, SubtitleAsk ask) {
    final found = source.find(ask);
    return Future.any([
      found,
      Future.wait([ask.ids, ask.chinese])
          .then((_) => found.timeout(source.limit)),
    ]);
  }

  static ({String source, String pattern})? _taken(Map? memory) =>
      switch (memory) {
        {'source': final String s, 'pattern': final String p} => (
          source: s,
          pattern: p,
        ),
        _ => null,
      };

  static int _best(SubtitleHit a, SubtitleHit b) => b.score.compareTo(a.score);

  Future<void> _from(SubtitleSource source, SubtitleAsk ask) async {
    final status = sources.firstWhere((s) => s.source == source.id);
    final run = _runs[source.id] = Object();
    bool late() => !identical(ask, _asked) || !identical(run, _runs[source.id]);
    try {
      final found = await _within(source, ask);
      if (late()) return;
      final before = _taken(_memory);
      final fresh = <SubtitleHit>[];
      for (final hit in found) {
        if (!rankSubtitle(hit, ask, before: before)) continue;
        final key =
            '${hit.source.name} ${hit.language} ${hit.hearingImpaired} '
            '${squashed(hit.name.replaceAll(RegExp(r' \(\d+\)'), ''))}';
        if (_keys.add(key)) fresh.add(hit);
      }
      status
        ..state = SubtitleSourceState.done
        ..count = fresh.length;
      if (_frozen) {
        hits.addAll(fresh..sort(_best));
      } else {
        hits
          ..addAll(fresh)
          ..sort(_best);
      }
    } catch (error) {
      if (late()) return;
      final failure = ServiceFailure.of(error);
      AppLogger.log('[subtitles] ${source.id.label}: $failure');
      status
        ..state = SubtitleSourceState.failed
        ..failure = failure;
      _unreached |= failure.unreached;
    }
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<File?> keptOf(SubtitleHit hit) async {
    if (!hit.onPage) return null;
    final folder = Directory(p.join((await _cache()).path, 'subtitles_found'));
    if (!await folder.exists()) return null;
    final name = _pageName(hit);
    await for (final file in folder.list()) {
      if (file is File && p.basenameWithoutExtension(file.path) == name) {
        return file;
      }
    }
    return null;
  }

  static String _pageName(SubtitleHit hit) =>
      'page-${md5.convert(utf8.encode(hit.url.path))}';

  Future<(List<int>, String)?> _bytesOf(SubtitleHit hit) async {
    Future<List<int>> from(Uri url) => _net.bytes(
      url,
      headers: hit.headers,
      within: const Duration(seconds: 20),
    );
    if (!hit.onPage) return (await from(hit.url), '');
    if (await keptOf(hit) case final kept?) {
      return (await kept.readAsBytes(), p.extension(kept.path));
    }
    final given = await openPage?.call(hit);
    if (given == null) return null;
    final bytes = await from(given);
    final ending = p.extension(given.path);
    final file = File(
      p.join(
        (await _cache()).path,
        'subtitles_found',
        '${_pageName(hit)}$ending',
      ),
    );
    await file.writeWhole(bytes);
    return (bytes, ending);
  }

  Future<SubtitleFile?> fetch(SubtitleHit hit) async {
    var usable = false;
    try {
      final given = await _bytesOf(hit);
      if (given == null) return null;
      final (bytes, ending) = given;
      final files = await subtitleFilesIn(
        bytes,
        '${hit.name}$ending',
        rar: _rar,
      );
      usable = files.length > 1;
      final file = _ofEpisode(files, hit.language);
      if (file == null) return _spoiled(hit, SubtitleProblem.broken);
      var text = decodeText(file.bytes);
      var lines = parseSubtitleLines(text);
      if (lines.isEmpty) return _spoiled(hit, SubtitleProblem.broken);
      if (lines.length < _fewestLines) {
        return _spoiled(hit, SubtitleProblem.fragment);
      }
      usable = true;
      final said = languagesOfText(
        [for (final l in lines) '${l.text}\n${l.second ?? ''}'].join('\n'),
      );
      if (said.isNotEmpty && !said.contains(hit.language)) {
        String base(String code) => code.split('-').first;
        final same = said
            .where((s) => base(s) == base(hit.language))
            .firstOrNull;
        final wanted = said.where(languages.contains).firstOrNull;
        hit.language = same ?? wanted ?? said.first;
        final two =
            said.length > 1 ||
            base(said.first) == 'zh' && lines.any((l) => l.second != null);
        if (same == null && !(two && wanted != null)) {
          return _spoiled(hit, SubtitleProblem.otherLanguage);
        }
      }
      final own = await _ownLines();
      hit.timed = false;
      if (canFit(own) && canFit(lines)) {
        final fit = await fitSubtitleApart(lines, own);
        if (fit == null) {
          hit.problem = SubtitleProblem.otherEpisode;
        } else {
          hit.timed = true;
          if (!fit.inTime) {
            text = retimed(text, fit.call);
            lines = parseSubtitleLines(text);
          }
        }
      }
      final format = RegExp(
        r'\.(ass|ssa|vtt)$',
        caseSensitive: false,
      ).firstMatch(file.name)?[1]?.toLowerCase();
      final kept = File(
        p.join(
          (await _cache()).path,
          'subtitles_found',
          '${md5.convert(utf8.encode('${hit.url} ${file.name}'))}'
              '.${format ?? 'srt'}',
        ),
      );
      await kept.parent.create(recursive: true);
      await kept.writeAsString(text);
      return (
        path: kept.path,
        language: hit.language,
        title: '${hit.source.label} · ${hit.name}',
        hit: hit,
        lines: lines,
        timedAnew: false,
      );
    } finally {
      if (!usable) await (await keptOf(hit))?.delete();
      _changed();
    }
  }

  Future<List<SubtitleLine>> _ownLines() async {
    try {
      return await ownLines?.call() ?? const [];
    } catch (e) {
      AppLogger.log('[subtitles] the video\'s own: $e');
      return const [];
    }
  }

  SubtitleBytes? _ofEpisode(List<SubtitleBytes> files, String language) {
    SubtitleBytes? best(List<SubtitleBytes> some) {
      for (final wanted in [language, unknownLanguage]) {
        for (final file in some) {
          if (languageOfLabel('', file.name) == wanted) return file;
        }
      }
      return some.firstOrNull;
    }

    final number = episode.episode;
    if (files.length < 2 || episode.film || number == null) return best(files);
    final said = [for (final file in files) _numbersOf(file.name)];
    final own = [
      for (final (i, (season, ep)) in said.indexed)
        if (ep == number && (season == null || season == episode.season))
          files[i],
    ];
    return own.isEmpty && said.any((s) => s.$2 != null)
        ? null
        : best(own.isEmpty ? files : own);
  }

  static (int?, int?) _numbersOf(String path) {
    final said = numbersIn(p.basename(path));
    if (said.$2 != null) return said;
    final folder = p.basename(p.dirname(path));
    final plain = RegExp(r'^\D{0,3}(\d{1,3})\D{0,3}$').firstMatch(folder)?[1];
    return plain == null ? numbersIn('$folder.srt') : (null, int.parse(plain));
  }

  Null _spoiled(SubtitleHit hit, SubtitleProblem problem) {
    hit.problem = problem;
  }

  Future<SubtitleFile?> take(SubtitleHit hit, {bool second = false}) async {
    final language = hit.language;
    final others = [
      hit,
      ...hits.where((h) => h != hit && h.language == language && !h.onPage),
    ];
    final insisted = hit.problem == SubtitleProblem.otherEpisode;
    final due = others.where((h) => h == hit || h.problem == null);
    final elsewhere = <SubtitleFile>[];
    for (final next in due.take(4)) {
      next.problem = null;
      try {
        final file = await fetch(next);
        if (file == null && next.onPage && next.problem == null) return null;
        if (file == null) continue;
        if (next.problem == SubtitleProblem.otherEpisode && !insisted) {
          elsewhere.add(file);
          continue;
        }
        return await _taking(file, second: second);
      } catch (e) {
        final failure = ServiceFailure.of(e);
        AppLogger.log('[subtitles] ${next.source.label}: $failure');
        next.problem = SubtitleProblem.broken;
        _unreached |= failure.unreached;
        _changed();
      }
    }
    if (elsewhere.isEmpty) return null;
    for (final file in elsewhere) {
      file.hit.problem = null;
    }
    _changed();
    return _taking(elsewhere.first, second: second);
  }

  Future<SubtitleFile> _taking(
    SubtitleFile file, {
    required bool second,
  }) async {
    final before = second ? _memory['second'] as Map? : _memory;
    final timedAnew =
        file.hit.timed && before?['source'] != null && before?['timed'] != true;
    await remember(file.hit, second: second);
    return (
      path: file.path,
      language: file.language,
      title: file.title,
      hit: file.hit,
      lines: file.lines,
      timedAnew: timedAnew,
    );
  }

  Future<void> remember(SubtitleHit hit, {bool second = false}) async {
    final ids = await _asked?.ids;
    final file = {
      'source': hit.source.name,
      'language': hit.language,
      'pattern': originPattern(hit.name),
      if (hit.timed) 'timed': true,
    };
    final by = switch ((episode.episode, playing.episode)) {
      (final int there, final int here) => there - here,
      _ => null,
    };
    _keep({
      ..._memory
        ..remove(second ? '' : 'missed')
        ..remove(second ? '' : 'timed')
        ..remove('asked'),
      'season': playing.season,
      if (by != null && (by != 0 || episode.season != playing.season))
        'asked': {'season': episode.season, 'by': by},
      'imdb': ?ids?.imdb,
      'title': ?_named,
      'film': episode.film,
      if (second) 'second': file else ...file,
    });
  }

  String? get wantedByItself {
    final memory = _memory;
    final language = memory['language'] as String?;
    if (memory['missed'] case {'episode': final int e, 'at': final int at}
        when e == episode.episode &&
            DateTime.now().millisecondsSinceEpoch - at <
                _missKept.inMilliseconds) {
      return null;
    }
    return language;
  }

  Future<SubtitleFile?> auto({bool second = false}) async {
    final kept = _memory['second'] as Map?;
    final language = second ? (kept?['language'] as String?) : wantedByItself;
    if (language == null) return null;
    await (_searching ?? search());
    if (second) {
      for (final hit in hits) {
        rankSubtitle(hit, _asked!, before: _taken(kept));
      }
      hits.sort(_best);
    }
    final candidates = [
      for (final hit in hits)
        if (hit.language == language &&
            (hit.sameRelease || hit.saysEpisode || episode.film) &&
            (!hit.onPage || await keptOf(hit) != null))
          hit,
    ];
    final file = candidates.isEmpty
        ? null
        : await take(candidates.first, second: second);
    if (file == null && !second && !_unreached) {
      _keep({
        ..._memory,
        'missed': {
          'episode': episode.episode,
          'at': DateTime.now().millisecondsSinceEpoch,
        },
      });
    }
    return file;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
