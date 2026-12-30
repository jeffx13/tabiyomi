import 'dart:async';

import 'package:mangayomi/modules/read_aloud/speech_engine.dart';

class FakeEngine implements SpeechEngine {
  final spoken = <({String text, int from, double rate})>[];
  final voices = <String>[];

  List<({String text, String scope})> upcoming = const [];
  Set<String> kept = const {};
  bool holds = true;
  Object? failure;
  Completer<bool>? _live;
  void Function(int, int)? _word;

  bool held = false;

  bool get speaking => _live != null;

  void hear(String word, [int after = 0]) {
    final at = spoken.last.text.indexOf(word, after);
    _word!(at, at + word.length);
  }

  void end({bool whole = true}) {
    final live = _live;
    _live = null;
    live?.complete(whole);
  }

  void fail(Object error) {
    final live = _live!;
    _live = null;
    live.completeError(error);
  }

  @override
  Future<bool> speak(
    String text, {
    int from = 0,
    String scope = '',
    required String voice,
    required double rate,
    required double pitch,
    void Function(int start, int end)? onWord,
  }) async {
    if (failure != null) throw failure!;
    end(whole: false);
    spoken.add((text: text, from: from, rate: rate));
    voices.add(voice);
    _word = onWord;
    return (_live = Completer<bool>()).future;
  }

  @override
  Future<bool> pause() async => held = holds && speaking;
  @override
  Future<bool> resume() async {
    held = false;
    return holds && speaking;
  }

  @override
  Future<void> stop() async {
    held = false;
    end(whole: false);
  }

  @override
  void prepare(
    Iterable<SpeechText> upcoming, {
    required String voice,
    String? quoteVoice,
    required double rate,
    required double pitch,
  }) => this.upcoming = [
    for (final t in upcoming) (text: t.text, scope: t.scope),
  ];
  @override
  void retain(Set<String> scopes) => kept = scopes;
}
