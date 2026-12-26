enum TtsState { stopped, playing, paused }

class TtsWordProgress {
  final int paragraphIndex;
  final int startOffset;
  final int endOffset;
  const TtsWordProgress({
    required this.paragraphIndex,
    required this.startOffset,
    required this.endOffset,
  });
}

class SpeechPart {
  const SpeechPart(
    this.paragraphs, {
    this.index = 0,
    this.offset = 0,
    this.id,
    this.scope = '',
  });

  final List<String> paragraphs;

  final int index;
  final int offset;

  final Object? id;

  final String scope;
}
