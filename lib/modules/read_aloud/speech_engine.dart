typedef SpeechText = ({String text, String scope, bool quoted});

abstract interface class SpeechEngine {
  Future<bool> speak(
    String text, {
    int from = 0,
    String scope = '',
    required String voice,
    required double rate,
    required double pitch,
    void Function(int start, int end)? onWord,
  });

  Future<bool> pause();

  Future<bool> resume();

  Future<void> stop();

  void prepare(
    Iterable<SpeechText> upcoming, {
    required String voice,
    String? quoteVoice,
    required double rate,
    required double pitch,
  });

  void retain(Set<String> scopes);
}

class SpeechEngineError implements Exception {
  const SpeechEngineError(this.message, {this.fallback = true});

  final String message;

  final bool fallback;

  @override
  String toString() => message;
}
