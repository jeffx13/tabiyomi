import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mangayomi/modules/read_aloud/azure_speech_settings.dart';
import 'package:mangayomi/modules/read_aloud/dialogue.dart';
import 'package:mangayomi/modules/read_aloud/sentences.dart';
import 'package:mangayomi/modules/read_aloud/speech_audio.dart';
import 'package:mangayomi/modules/read_aloud/speech_cursor.dart';
import 'package:mangayomi/modules/read_aloud/speech_engine.dart';
import 'package:mangayomi/modules/read_aloud/speech_html.dart';
import 'package:mangayomi/modules/read_aloud/speech_lock_screen.dart';
import 'package:mangayomi/modules/read_aloud/speech_pace.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';
import 'package:mangayomi/modules/read_aloud/speech_rules.dart';
import 'package:mangayomi/modules/read_aloud/speech_voices.dart';
import 'package:mangayomi/modules/read_aloud/voices.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/volume_keys.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';

/// Each command bumps _run, older async work must give up
class NovelTtsService extends ChangeNotifier {
  NovelTtsService({
    SpeechEngine? engine,
    Future<SpeechEngine?> Function() cloud = azureSpeechEngine,
    this._now = DateTime.now,
  }) : _voices = SpeechVoices(engine: engine, cloud: cloud);

  static NovelTtsService instance = NovelTtsService();

  bool get isSupported => readAloudAvailable;

  final DateTime Function() _now;

  final SpeechVoices _voices;
  late final _audio = SpeechAudio(_quietAudio);
  late final lockScreen = SpeechLockScreen(this, _audio);
  late final _pace = SpeechPace(_now);

  late SpeechEngine _engine = _voices.local;

  (SpeechEngine, String)? _quote;

  (SpeechEngine, String)? _narrator;
  int _until = 0;

  final _stateController = StreamController<TtsState>.broadcast();
  final _paragraphIndexController = StreamController<int>.broadcast();
  final _wordProgressController = StreamController<TtsWordProgress>.broadcast();
  final _errorController = StreamController<String>.broadcast();
  final _fallbackController = StreamController<String>.broadcast();
  final _chapterDoneController = StreamController<bool>.broadcast();

  Stream<TtsState> get stateStream => _stateController.stream;

  Stream<int> get paragraphIndexStream => _paragraphIndexController.stream;
  Stream<TtsWordProgress> get wordProgressStream =>
      _wordProgressController.stream;

  Stream<String> get errorStream => _errorController.stream;

  Stream<String> get fallbackStream => _fallbackController.stream;

  Stream<bool> get chapterDoneStream => _chapterDoneController.stream;

  Future<SpeechPart?> Function(bool skipped)? onEnd;

  int? readOnFrom;

  TtsState _state = TtsState.stopped;
  TtsState get state => _state;

  SpeechPart? _part;

  SpeechPart? get part => _part;

  SpeechPart? _ahead;

  set ahead(SpeechPart? next) {
    _ahead = next;
    _keepAudio();
    if (_state != TtsState.playing || _loading || _narrator == null) return;
    final spoken = applySpeechRules(_at.paragraph, _rules).text;
    _prepare(_narrator!, spoken, _until);
  }

  void _keepAudio() {
    for (final engine in {_engine, ?_narrator?.$1, ?_quote?.$1}) {
      engine.retain({?_part?.scope, ?_ahead?.scope});
    }
  }

  final _at = SpeechCursor();
  List<String> get paragraphs => _at.paragraphs;
  int get currentIndex => _at.index;

  TtsWordProgress get spoken => _at.spoken;

  int get position => _at.position;

  int _run = 0;
  Duration _read = Duration.zero;
  DateTime? _readingFrom;
  bool _loading = false;
  bool _heldByEngine = false;
  Timer? _restartTimer;

  double _speed = 1.0;
  double _pitch = 1.0;
  Duration _skipAmount = const Duration(seconds: 10);

  DateTime? _uttered;
  List<SpeechRule> _rules = const [];

  void _setState(TtsState s) {
    _state = s;
    _waiting = false;
    if (s == TtsState.stopped) _part = null;
    VolumeKeys.sounds(this, on: s == TtsState.playing);
    _read = _readFor;
    _readingFrom = s == TtsState.playing ? _now() : null;
    _stateController.add(s);
    notifyListeners();
    lockScreen.show();
  }

  double get pace => _pace.perSecond(_speed);

  void setSpeed(double speed) {
    if (speed == _speed) return;
    _speed = speed;
    _changed();
  }

  void setPitch(double pitch) {
    if (pitch == _pitch) return;
    _pitch = pitch;
    _changed();
  }

  Duration get skipAmount => _skipAmount;
  void setSkipAmount(Duration amount) {
    if (amount == _skipAmount) return;
    _skipAmount = amount;
    if (_state != TtsState.stopped) lockScreen.show();
  }

  void setLanguage(String? language) {
    if (_voices.setLanguage(language)) _changed();
  }

  void setVoices(
    Map<String, Map<String, String>> voices, [
    Map<String, Map<String, String>> dialogue = const {},
  ]) {
    if (_voices.setVoices(voices, dialogue)) _changed();
  }

  void retryCloud() {
    _voices.cloudFailed = false;
    _changed();
  }

  void setRules(List<SpeechRule> rules) {
    if (listEquals(_rules, rules)) return;
    _rules = rules;
    _changed();
  }

  void _changed() {
    if (_state == TtsState.stopped) return;
    _heldByEngine = _heldByEngine && _state == TtsState.playing;
    _uttered = null;
    _pace.cut();
    _restartTimer?.cancel();
    if (_state != TtsState.playing) return;
    _restartTimer = Timer(const Duration(milliseconds: 250), () {
      if (_state == TtsState.playing && !_loading) {
        unawaited(_moveTo(_at.index, _at.position));
      }
    });
  }

  Future<List<dynamic>> getLanguages() async =>
      isSupported ? await _voices.system.languages() : const [];

  Future<List<Voice>> getVoices() => _voices.installed();

  List<SpeechRun> _runs(String text) => _quote == null
      ? [(start: 0, end: text.length, quoted: false)]
      : dialogueRuns(text);

  void _prepare((SpeechEngine, String) narrator, String spoken, int upTo) {
    final quote = _quote;
    Iterable<SpeechText> upcoming() sync* {
      for (final (part, from) in [
        if (_part case final part?) (part, _at.index),
        if (_ahead case final next?) (next, 0),
      ]) {
        for (final (i, p) in part.paragraphs.indexed.skip(from)) {
          final under = identical(part, _part) && i == _at.index;
          final text = under ? spoken : applySpeechRules(p, _rules).text;
          for (final run in _runs(text)) {
            if (under && run.start < upTo) continue;
            yield (
              text: text.substring(run.start, run.end),
              scope: part.scope,
              quoted: run.quoted,
            );
          }
        }
      }
    }

    for (final engine in {narrator.$1, ?quote?.$1}) {
      final mine = identical(engine, narrator.$1);
      final theirs = identical(engine, quote?.$1) ? quote!.$2 : null;
      engine.prepare(
        mine ? upcoming() : upcoming().where((t) => t.quoted),
        voice: mine ? narrator.$2 : theirs!,
        quoteVoice: theirs,
        rate: _speed,
        pitch: _pitch,
      );
    }
  }

  Future<void> speak(
    String htmlContent, {
    int startIndex = 0,
    int startOffset = 0,
    List<String>? paragraphs,
  }) => start(
    SpeechPart(
      paragraphs ?? extractParagraphs(htmlContent),
      index: startIndex,
      offset: startOffset,
    ),
  );

  Future<void> start(SpeechPart part, {bool paused = false}) async {
    if (!isSupported || part.paragraphs.isEmpty) return;
    final run = ++_run;
    _loading = false;
    _load(part);
    _setState(paused ? TtsState.paused : TtsState.playing);
    _emitPosition();
    await getVoices();
    if (run != _run) return;
    await _engine.stop();
    if (run == _run && _state == TtsState.playing) unawaited(_play(run));
  }

  void _load(SpeechPart part) {
    _part = part;
    _ahead = null;
    _voices.cloudFailed = false;
    _at.paragraphs = part.paragraphs;
    _place(part.index.clamp(0, part.paragraphs.length - 1), part.offset);
  }

  Duration get _readFor => switch (_readingFrom) {
    final from? => _read + _now().difference(from),
    null => _read,
  };

  void _place(int index, int offset) {
    _restartTimer?.cancel();
    _at.move(index, offset);
    _heldByEngine = false;
    _pace.cut();
    _read = Duration.zero;
    if (_readingFrom != null) _readingFrom = _now();
  }

  void _emitPosition() {
    if (_at.markPlace()) {
      final said = _at.spoken;
      if (said.startOffset < 0) {
        _paragraphIndexController.add(said.paragraphIndex);
      } else {
        _wordProgressController.add(said);
      }
    }
    notifyListeners();
  }

  Future<void> _play(int run) async {
    // iOS suspends a background app in the silence before the next text
    final grace = SpeechGrace()..hold();
    SpeechPart? keptFor;
    try {
      await _audio.claim();
      await _voices.load();
      if (run != _run) return;
      paragraph:
      while (run == _run && _state == TtsState.playing) {
        final spoken = applySpeechRules(_at.paragraph, _rules);
        final from = spoken.spokenOffset(_at.offset);
        if (spoken.text.substring(from).trim().isNotEmpty) {
          final narrator = await _voices.chosen();
          final quote = await _voices.dialogue();
          if (run != _run) return;
          if (narrator.$2 != _narrator?.$2) _pace.forget();
          _narrator = narrator;
          _quote = quote;
          if (!identical(keptFor, _part)) {
            keptFor = _part;
            _keepAudio();
          }
          for (final piece in _runs(spoken.text)) {
            if (piece.end <= from) continue;
            final (engine, voice) = piece.quoted ? quote! : narrator;
            if (piece.start > from) _at.reach(spoken.sourceOffset(piece.start));
            if (!identical(engine, _engine)) {
              await _engine.stop();
              if (run != _run) return;
              _engine = engine;
            }
            _until = piece.end;
            _prepare(narrator, spoken.text, piece.end);
            _pace.cut();
            _uttered = _now();
            final bool whole;
            try {
              whole = await engine.speak(
                spoken.text.substring(piece.start, piece.end),
                from: math.max(0, from - piece.start),
                scope: _part!.scope,
                voice: voice,
                rate: _speed,
                pitch: _pitch,
                onWord: (start, end) {
                  if (run != _run) return;
                  grace.letGo();
                  _heard(
                    spoken.sourceRange(piece.start + start, piece.start + end),
                  );
                },
              );
            } on SpeechEngineError catch (e) {
              if (run != _run) return;
              if (identical(engine, _voices.local) || !e.fallback) rethrow;
              AppLogger.log(
                "[read aloud] the system's voice takes over: $e",
                logLevel: LogLevel.warning,
              );
              _voices.cloudFailed = true;
              _at.stay();
              _fallbackController.add(e.message);
              continue paragraph;
            }
            if (run != _run) return;
            if (!whole) return _cutOff();
            if (_uttered case final at?
                when !_at.heardAny && identical(engine, _voices.local)) {
              _pace.heardWhole(
                _at.paragraph,
                _at.offset,
                spoken.sourceOffset(piece.end),
                at,
                _speed,
              );
            }
          }
        }
        grace.hold();
        if (_at.index + 1 < _at.paragraphs.length) {
          _place(_at.index + 1, 0);
          _emitPosition();
        } else if (!await _goOn(run, skipped: false)) {
          return;
        }
      }
    } catch (e) {
      if (run != _run) return;
      AppLogger.log('[read aloud] engine error: $e');
      _errorController.add('$e');
      _cutOff();
    } finally {
      grace.letGo();
    }
  }

  void _cutOff() {
    _at.stay();
    _heldByEngine = false;
    if (_state == TtsState.playing) _setState(TtsState.paused);
    _audio.releaseLater();
  }

  void _heard((int, int) word) {
    final (start, end) = word;
    _at.heard(start, end);
    _pace.heard(_at.paragraph, start, _speed);
    _wordProgressController.add(_at.spoken);
  }

  Future<bool> _goOn(int run, {required bool skipped}) async {
    final ask = onEnd;
    if (ask == null) {
      _chapterDoneController.add(skipped);
      _setState(TtsState.stopped);
      _audio.releaseLater();
      return false;
    }
    _loading = true;
    SpeechPart? next;
    try {
      next = await ask(skipped);
    } catch (e) {
      AppLogger.log('[read aloud] could not read on: $e');
      if (run != _run) return false;
      _loading = false;
      _place(_at.index, _at.paragraph.length);
      _errorController.add(failureInWords(e));
      if (_state == TtsState.playing) _setState(TtsState.paused);
      _audio.releaseLater();
      return false;
    }
    if (run != _run) return false;
    _loading = false;
    if (next == null || next.paragraphs.isEmpty) {
      await stop();
      return false;
    }
    _load(next);
    _emitPosition();
    return true;
  }

  Future<void> toggle() => _state == TtsState.playing ? pause() : resume();

  bool get waiting => _waiting;
  bool _waiting = false;

  void wait() {
    if (_state != TtsState.playing) return;
    unawaited(pause());
    _waiting = true;
  }

  void goOn() {
    if (_waiting) unawaited(resume());
  }

  Future<void> pause({bool hold = true}) async {
    _waiting = false;
    if (_state != TtsState.playing) return;
    _at.stay();
    _uttered = null;
    _pace.cut();
    _setState(TtsState.paused);
    _audio
      ..doubt()
      ..releaseLater();
    if (_loading) return;
    final run = _run;
    final held = hold && await _engine.pause();
    if (run != _run || _state != TtsState.paused) {
      // Resume can arrive before the platform has paused
      if (held && run == _run) await _engine.resume();
      return;
    }
    _heldByEngine = held;
    if (held) return;
    _run++;
    await _engine.stop();
  }

  Future<void> resume() async {
    if (_state != TtsState.paused) return;
    _audio.keep();
    final held = _heldByEngine;
    _heldByEngine = false;
    _voices.cloudFailed = false;
    _setState(TtsState.playing);
    final run = _run;
    await _audio.claim();
    if (run != _run || _state != TtsState.playing || _loading) return;
    if (held) {
      if (await _engine.resume()) return;
      if (run != _run || _state != TtsState.playing) return;
    }
    await _moveTo(_at.index, _at.offset);
  }

  /// A paused utterance resumes silent after audio release, drop it
  Future<bool> _quietAudio() async {
    if (_state == TtsState.playing) return false;
    if (_heldByEngine) await _letGo();
    return _state != TtsState.playing;
  }

  Future<void> _letGo() async {
    if (_state != TtsState.paused || _loading) return;
    _run++;
    _heldByEngine = false;
    await _engine.stop();
  }

  Future<void> stop() async {
    final run = ++_run;
    _loading = false;
    _audio.keep();
    _restartTimer?.cancel();
    _heldByEngine = false;
    _setState(TtsState.stopped);
    _at.reset();
    if (!isSupported) return;
    await _engine.stop();
    if (run == _run) await _audio.release();
  }

  Future<void> skipNext() async {
    if (_state == TtsState.stopped || _loading) return;
    if (_at.next case (final index, final offset)) {
      return _moveTo(index, offset);
    }
    return _skipToNextText();
  }

  Future<void> skipBy(Duration by) async {
    if (_state == TtsState.stopped || _loading && !by.isNegative) return;
    final to = speechJump(
      _at.paragraphs,
      _at.index,
      _at.position,
      (by.inMilliseconds / 1000 * _pace.perSecond(_speed)).round(),
    );
    if (to == null) return _skipToNextText();
    final (index, offset) = to;
    if (index == _at.index && offset == _at.position) return;
    return _moveTo(index, offset);
  }

  Future<void> _skipToNextText() async {
    final run = ++_run;
    _heldByEngine = false;
    await _engine.stop();
    if (run != _run) return;
    final grace = SpeechGrace()..hold();
    try {
      if (await _goOn(run, skipped: true) && _state == TtsState.playing) {
        unawaited(_play(run));
      }
    } finally {
      grace.letGo();
    }
  }

  Future<void> skipPrevious() async {
    if (_state == TtsState.stopped) return;
    final begun = _at.wordsHeard == 0
        ? _readFor > const Duration(seconds: 3)
        : _at.wordsHeard > 2;
    final (index, offset) = _at.previous(begun: begun);
    return _moveTo(index, offset);
  }

  Future<void> _moveTo(int index, int offset) async {
    final run = ++_run;
    _loading = false;
    _place(index, offset);
    _emitPosition();
    await _engine.stop();
    if (run == _run && _state == TtsState.playing) unawaited(_play(run));
  }

  SpeechEngine? _sampling;
  int _samples = 0;

  Future<void> sample(
    String text, {
    required String locale,
    Voice? voice,
    required double rate,
    required double pitch,
  }) async {
    if (!isSupported) return;
    final asked = ++_samples;
    wait();
    await _letGo();
    await _sampling?.stop();
    await _voices.load();
    final cloud = voice != null && isCloudVoice(voice)
        ? await _voices.cloud()
        : null;
    if (asked != _samples || _state == TtsState.playing) return;
    final engine = _sampling = cloud ?? _voices.local;
    await engine.speak(
      text,
      scope: 'sample',
      voice: cloud != null
          ? voice!['name']!
          : voice != null
          ? SpeechVoices.systemId(voice)
          : _voices.systemVoice(locale),
      rate: rate,
      pitch: pitch,
    );
  }

  Future<void> endSample() async {
    _samples++;
    final engine = _sampling;
    _sampling = null;
    await engine?.stop();
    goOn();
  }

  int _words = 0;

  Future<void> speakWord(
    String word,
    String language, {
    Future<bool> Function()? recording,
  }) async {
    if (!isSupported || _state == TtsState.playing || word.isEmpty) return;
    final asked = ++_words;
    if (_state == TtsState.paused && !_loading) {
      _run++;
      _heldByEngine = false;
    }
    if (recording != null && await recording()) return;
    await _voices.load();
    if (_state == TtsState.playing || asked != _words) return;
    await _voices.system.speak(
      word,
      voice: _voices.systemVoice(language),
      rate: 1,
      pitch: 1,
    );
  }

  Future<({Uint8List bytes, String ext})?> wordFile(
    String word,
    String language,
  ) async {
    if (!isSupported || _state == TtsState.playing) return null;
    await _voices.load();
    // The system voice can't write a file with a paused utterance
    if (identical(_engine, _voices.system)) await _letGo();
    final bytes = await _voices.system.toFile(
      word,
      voice: _voices.systemVoice(language),
    );
    return bytes == null ? null : (bytes: bytes, ext: 'wav');
  }

  Future<void> endWord() async {
    _words++;
    if (!isSupported) return;
    if (_state != TtsState.playing || !identical(_engine, _voices.system)) {
      await _voices.system.stop();
    }
  }
}
