import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/learning_options.dart';
import 'package:mangayomi/models/video.dart' as vid;
import 'package:mangayomi/modules/lookup/book_lookup.dart';
import 'package:mangayomi/modules/player/utils/audio_track_label.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/picture_text/picture_reader.dart';
import 'package:mangayomi/services/subtitles/subtitle_file.dart';
import 'package:mangayomi/services/subtitles/subtitle_lines.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/text_decoder.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

abstract class LinesMpv {
  Future<String> get(String property);
  Future<void> set(String property, String value);
  Future<void> command(List<String> command);
}

class NativeLinesMpv implements LinesMpv {
  NativeLinesMpv(this.player);
  final NativePlayer player;

  @override
  Future<String> get(String property) => player.getProperty(property);
  @override
  Future<void> set(String property, String value) =>
      player.setProperty(property, value);
  @override
  Future<void> command(List<String> command) => player.command(command);
}

final linesMpvProvider = Provider<LinesMpv? Function(Player player)>(
  (ref) =>
      (player) => switch (player.platform) {
        final NativePlayer mpv => NativeLinesMpv(mpv),
        _ => null,
      },
);

final pictureReadProvider = Provider((ref) => readPicture);

enum LinesFound { all, soFar, pictures, none }

typedef FirstLines = ({LinesFound found, List<SubtitleLine> lines});

typedef LineTrack = ({
  String? id,
  String? title,
  String? language,
  String? file,
  String? codec,
  bool external,
});

typedef LineWord = ({bool second, int start, int end, String line});

class PlayerLines extends ChangeNotifier {
  PlayerLines({
    required this.player,
    required this.picks,
    required this.useLibass,
    required this.learning,
    this.mpv,
  }) {
    _of[player] = this;
    picks.addListener(update);
    _subscriptions = [
      player.stream.subtitle.listen(_read),
      player.stream.tracks.listen((_) => update()),
      player.stream.track.listen((_) => update()),
      player.stream.duration.listen((_) => update()),
      player.stream.playing.listen(_playing),
    ];
  }

  static final _of = Expando<PlayerLines>();
  static PlayerLines? of(Player player) => _of[player];

  final Player player;
  final SeriesPicks picks;
  final bool useLibass;
  final LearningOptions Function() learning;

  final LinesMpv? mpv;

  late final List<StreamSubscription<Object?>> _subscriptions;

  int? get episode => _episode;
  int? _episode;
  List<vid.Track> get _sources => _video?.subtitles ?? const [];

  vid.Video? _video;
  bool _inPip = false, _soundOnly = false, _disposed = false;

  bool get appDraws => _appDraws;
  bool _appDraws = false;

  bool get firstByMpv => _firstByMpv;
  bool _firstByMpv = false;

  LineTrack? _first;

  LineTrack? get second => _second;
  LineTrack? _second;
  bool get ownTiming => _ownTiming;
  bool _ownTiming = false;

  bool _hidden = false;

  void follow({
    required int? episode,
    required vid.Video video,
    required bool inPip,
    required bool soundOnly,
  }) {
    if (episode != _episode) {
      _pickedId = null;
      close();
      cover();
      _seen.clear();
      _heard.clear();
      files.clear();
      heard.value++;
    }
    _episode = episode;
    _video = video;
    _inPip = inPip;
    _soundOnly = soundOnly;
    unawaited(update());
  }

  Future<void>? _updating;
  bool _again = false;

  Future<void> update() {
    _again = true;
    return _updating ??= _update().whenComplete(() => _updating = null);
  }

  Future<void> _update() async {
    while (_again && !_disposed) {
      _again = false;
      try {
        await _apply();
      } catch (error, stack) {
        recordError(error, stack: stack, source: 'subtitle lines');
      }
    }
  }

  Future<void> _apply() async {
    final mpv = this.mpv;
    if (mpv == null) return;
    final options = learning();
    final wanted = options.secondSubtitle != null || picks.second != null;
    final redraws =
        options.tapSubtitle || options.hiddenLine || options.plainSubtitles;
    if (!redraws && !wanted && !_hidden && !_appDraws && _second == null) {
      return;
    }
    final shown = !_inPip && !_soundOnly;
    var tracks = await _tracks(mpv);
    // mpv silently refuses a first-line track that is already the second line
    final asked = player.state.track.subtitle.id;
    if (asked != 'no' && asked == await mpv.get('secondary-sid')) {
      await mpv.set('secondary-sid', 'no');
      await mpv.set('sid', asked);
    }
    final firstId = await mpv.get('current-tracks/sub/id');
    final first = _first = tracks.where((t) => t.id == firstId).firstOrNull;
    var second = !_soundOnly && player.state.duration > Duration.zero
        ? _wantedSecond(tracks, first, options)
        : null;
    if (second != null && second.id == null) {
      final file = await _fileOf(second.file!);
      await mpv.command([
        'sub-add',
        file,
        'auto',
        second.title ?? 'external',
        second.language ?? 'auto',
      ]);
      tracks = await _tracks(mpv);
      second = tracks.where((t) => t.file == file).lastOrNull;
    }
    if (_disposed) return;
    final id = second?.id ?? 'no';
    final held = await mpv.get('secondary-sid');
    if (held != id && !(id == 'no' && held.isEmpty)) {
      await mpv.set('secondary-sid', id);
    }
    final draws = shown && (second != null || redraws);
    final pictures = _isPictures(first?.codec);
    final hide = draws && !pictures;
    if (hide != _hidden) {
      _hidden = hide;
      await mpv.set('sub-visibility', !hide && useLibass ? 'yes' : 'no');
    }
    var own = false;
    if (second != null) {
      await mpv.set('secondary-sub-visibility', 'no');
      own = first != null && !(_ofStream(first) && _ofStream(second));
      final delay = (own ? picks.secondDelayMs : picks.subDelayMs) ?? 0;
      await mpv.set('secondary-sub-delay', '${delay / 1000}');
    }
    if (_disposed) return;
    if (draws != _appDraws ||
        pictures != _firstByMpv ||
        second != _second ||
        own != _ownTiming) {
      _appDraws = draws;
      _firstByMpv = pictures;
      _second = second;
      _ownTiming = own;
      notifyListeners();
    }
    if (second case LineTrack(:final file?, :final codec)
        when !file.startsWith('http') && !_isPictures(codec)) {
      await _linesIn(file);
    }
  }

  bool _ofStream(LineTrack track) =>
      !track.external || _sources.any((s) => s.label == track.title);

  static bool _isPictures(String? codec) =>
      codec != null &&
      const ['pgs', 'dvd_sub', 'dvb_sub', 'xsub'].any(codec.contains);

  static Future<List<LineTrack>> _tracks(LinesMpv mpv) async {
    final said = await mpv.get('track-list');
    if (said.isEmpty) return const [];
    return [
      for (final track in jsonDecode(said) as List)
        if (track case {'type': 'sub', 'id': final Object id})
          (
            id: '$id',
            title: track['title'] as String?,
            language: track['lang'] as String?,
            file: track['external-filename'] as String?,
            codec: track['codec'] as String?,
            external: track['external'] == true,
          ),
    ];
  }

  LineTrack? _wantedSecond(
    List<LineTrack> tracks,
    LineTrack? first,
    LearningOptions options,
  ) {
    final pick = picks.second;
    if (pick?.off ?? false) return null;
    final picked = tracks
        .where((t) => t.id == _pickedId && t.id != first?.id)
        .firstOrNull;
    if (picked != null) return picked;
    if (pick != null) {
      final added = picks.addedSubtitle(_episode, second: true);
      if (added != null) {
        return tracks.where((t) => t.file == added.id).lastOrNull ??
            (
              id: null,
              title: added.title,
              language: added.language,
              file: added.id,
              codec: null,
              external: true,
            );
      }
    }
    final others = [
      for (final track in tracks)
        if (track.id != first?.id &&
            (first == null ||
                track.title == null ||
                track.title != first.title))
          track,
      for (final source in _sources)
        if (source.label != first?.title &&
            !tracks.any((t) => t.title == source.label) &&
            (source.file?.isNotEmpty ?? false))
          _ofSource(source),
    ];
    if (pick != null) {
      final i = sameTrackIndex(
        [for (final t in others) (title: t.title, language: t.language)],
        pick.title,
        pick.language,
      );
      return i < 0 ? null : others[i];
    }
    final language = options.secondSubtitle;
    if (language == null) return null;
    return others
        .where(
          (t) =>
              audioTrackLanguagesMatch(t.language, language) ||
              audioTrackLanguagesMatch(t.title, language),
        )
        .firstOrNull;
  }

  static Future<String> _fileOf(String track) async {
    if (track.startsWith('http') ||
        track.startsWith('file') ||
        !track.contains('\n')) {
      return track;
    }
    final file = File(
      p.join(
        Directory.systemTemp.path,
        'second-${md5.convert(utf8.encode(track))}.srt',
      ),
    );
    await file.writeAsString(track);
    return file.path;
  }

  Future<List<LineTrack>> choices() async {
    final mpv = this.mpv;
    final tracks = mpv == null ? <LineTrack>[] : await _tracks(mpv);
    final firstId = mpv == null ? '' : await mpv.get('current-tracks/sub/id');
    return [
      for (final track in tracks)
        if (track.id != firstId) track,
      for (final source in _sources)
        if (!tracks.any((t) => t.title == source.label) &&
            (source.file?.isNotEmpty ?? false))
          _ofSource(source),
    ];
  }

  static LineTrack _ofSource(vid.Track source) => (
    id: null,
    title: source.label,
    language: source.label,
    file: source.file,
    codec: null,
    external: true,
  );

  String? _pickedId;

  Future<void> pickSecond(SubtitleTrack? track, {String? id}) async {
    _pickedId = id;
    picks.forgetSubtitle(_episode, second: true);
    picks.second = track == null
        ? const TrackPick(off: true)
        : TrackPick.subtitle(track);
    await update();
  }

  Future<void> addSecond(SubtitleTrack track, {bool timedAnew = false}) async {
    final episode = _episode;
    _pickedId = null;
    if (timedAnew) picks.secondDelayMs = null;
    picks.second = TrackPick.subtitle(track);
    if (episode != null) {
      try {
        final bytes = await File(track.id).readAsBytes();
        await picks.keepSubtitle(episode, bytes, track, second: true);
        final copy = picks.addedSubtitle(episode, second: true)?.id;
        if (copy != null) files.remove(copy);
      } catch (error, stack) {
        recordError(error, stack: stack, source: 'second subtitle');
      }
    }
    await update();
  }

  Future<T> drawnByMpv<T>(Future<T> Function() take) async {
    final mpv = this.mpv;
    if (mpv == null || !_hidden || !useLibass) return take();
    await mpv.set('sub-visibility', 'yes');
    try {
      return await take();
    } finally {
      await mpv.set('sub-visibility', 'no');
    }
  }

  Future<void> stepLine(int by) =>
      mpv?.command(['sub-seek', '$by']) ?? Future.value();

  Duration timeInVideo(Duration time, {bool second = false}) =>
      time * (picks.subSpeed ?? 1) +
      Duration(
        milliseconds:
            (second && _ownTiming ? picks.secondDelayMs : picks.subDelayMs) ??
            0,
      );

  final _heard = <String, Map<Duration, SubtitleLine>>{};
  final heard = ValueNotifier(0);

  final files = <String, List<SubtitleLine>>{};

  Future<FirstLines> firstLines() async {
    const nothing = <SubtitleLine>[];
    final mpv = this.mpv;
    if (mpv == null) return (found: LinesFound.none, lines: nothing);
    final tracks = await _tracks(mpv);
    final id = await mpv.get('current-tracks/sub/id');
    final first = tracks.where((t) => t.id == id).firstOrNull;
    if (first == null) return (found: LinesFound.none, lines: nothing);
    if (_isPictures(first.codec)) {
      return (found: LinesFound.pictures, lines: nothing);
    }
    final file = first.file;
    var all = files[file];
    if (all == null && first.external && file != null) {
      try {
        all = await _linesIn(file);
      } catch (error, stack) {
        recordError(error, stack: stack, source: 'subtitle lines');
      }
    }
    if (all != null && all.isNotEmpty) {
      return (found: LinesFound.all, lines: all);
    }
    return (
      found: LinesFound.soFar,
      lines: [...?_heard[id]?.values]
        ..sort((a, b) => a.start.compareTo(b.start)),
    );
  }

  Future<List<SubtitleLine>> _linesIn(String file) async =>
      files[file] ??= parseSubtitleLines(
        decodeText(
          await fetchSubtitle(
            file,
            MClient.httpClient(settings: MClient.downloadSettings),
            video: _video?.url ?? '',
            headers: _video?.headers,
          ),
        ),
      );

  static final _signs = RegExp(
    r'(?<![a-z])(signs?|songs?|forced)(?![a-z])',
    caseSensitive: false,
  );

  (String?, Future<List<SubtitleLine>>)? _own;

  Future<List<SubtitleLine>> ownLines() {
    final video = _video?.url;
    if (_own?.$1 != video) _own = null;
    final (_, lines) = _own ??= (video, _readOwnLines());
    return lines.timeout(const Duration(seconds: 6), onTimeout: () => const []);
  }

  Future<List<SubtitleLine>> _readOwnLines() async {
    final told = await Future.wait([
      for (final track
          in _sources
              .where((t) => t.file?.isNotEmpty ?? false)
              .where((t) => !_signs.hasMatch(t.label ?? ''))
              .take(2))
        _linesIn(track.file!).catchError((_) => const <SubtitleLine>[]),
    ]);
    return told.fold<List<SubtitleLine>>(
      const [],
      (most, lines) => lines.length > most.length ? lines : most,
    );
  }

  Future<void> _collect(String text) async {
    final mpv = this.mpv;
    if (mpv == null) return;
    final id = await mpv.get('current-tracks/sub/id');
    final start = double.tryParse(await mpv.get('sub-start'));
    final end = double.tryParse(await mpv.get('sub-end'));
    if (_disposed || id.isEmpty || start == null) return;
    final from = Duration(milliseconds: (start * 1000).round());
    final lines = _heard[id] ??= {};
    if (lines[from]?.text == text) return;
    lines[from] = (
      start: from,
      end: Duration(milliseconds: ((end ?? start) * 1000).round()),
      text: text,
      second: null,
    );
    heard.value++;
  }

  final _seen = <String>[];

  String _firstText = '';

  void _read(List<String> lines) {
    final text = lines.firstOrNull?.trim() ?? '';
    if (text == _firstText) return;
    _firstText = text;
    if (text.isNotEmpty) {
      _seen.add(text);
      if (_seen.length > 4) _seen.removeAt(0);
      unawaited(_collect(text));
    }
  }

  String around(String line, {bool second = false}) {
    final file = files[(second ? _second : _first)?.file];
    if (file != null) {
      final at = player.state.position;
      final i = file.indexWhere(
        (l) => timeInVideo(l.end, second: second) >= at,
      );
      if (i >= 0) {
        return [
          for (var n = i - 2; n <= i + 2; n++)
            if (n >= 0 && n < file.length) file[n].text,
        ].join('\n');
      }
    }
    if (second) return line;
    return [..._seen.where((s) => s != line), line].join('\n');
  }

  bool get revealed => _revealed;
  bool _revealed = false, _ranBeforeReveal = false, _stays = false;

  void reveal({bool locked = false}) {
    if (_revealed) return;
    _revealed = true;
    _stays = learning().tapSubtitle && !locked;
    _ranBeforeReveal = _stays && player.state.playing;
    if (_ranBeforeReveal) unawaited(player.pause());
    notifyListeners();
  }

  void letGo() {
    if (!_stays) cover();
  }

  void cover() {
    if (!_revealed) return;
    _revealed = _ranBeforeReveal = false;
    notifyListeners();
  }

  void _playing(bool playing) {
    if (!playing) return;
    if (marks.isNotEmpty) {
      marks = const [];
      notifyListeners();
    }
    cover();
  }

  bool Function(Offset at)? holdPicture;

  final card = ValueNotifier<BookLookup?>(null);
  LineWord? get word => _word;
  LineWord? _word;
  bool _resume = false;

  List<Rect> marks = const [];

  void open(BookLookup lookup, {LineWord? word, List<Rect> marks = const []}) {
    if (card.value == null) {
      _resume = player.state.playing || _ranBeforeReveal;
      if (player.state.playing) unawaited(player.pause());
    }
    _word = word;
    this.marks = marks;
    card.value = lookup;
    notifyListeners();
  }

  void close() {
    if (card.value == null) return;
    card.value = null;
    _word = null;
    marks = const [];
    if (_resume) unawaited(player.play());
    notifyListeners();
  }

  void stayPaused() => _resume = _ranBeforeReveal = false;

  Future<Uint8List?> frame() => player.screenshot(format: 'image/jpeg');

  @override
  void dispose() {
    _disposed = true;
    picks.removeListener(update);
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    card.dispose();
    heard.dispose();
    super.dispose();
  }
}
