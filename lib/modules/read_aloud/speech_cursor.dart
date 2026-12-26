import 'dart:math' as math;

import 'package:mangayomi/modules/read_aloud/sentences.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';

class SpeechCursor {
  List<String> paragraphs = const [];
  int index = 0;
  int offset = 0;
  int _wordStart = -1;

  int wordsHeard = 0;

  TtsWordProgress get spoken => _spoken;
  var _spoken = const TtsWordProgress(
    paragraphIndex: 0,
    startOffset: -1,
    endOffset: -1,
  );

  String get paragraph => paragraphs[index];

  int get position => _wordStart >= 0 ? _wordStart : offset;

  bool get heardAny => _wordStart >= 0;

  void move(int to, int at) {
    index = to;
    offset = at.clamp(0, paragraph.length);
    _wordStart = -1;
    wordsHeard = 0;
  }

  void stay() => offset = position;

  void reach(int at) {
    offset = at.clamp(0, paragraph.length);
    _wordStart = -1;
  }

  void reset() {
    index = 0;
    offset = 0;
    _wordStart = -1;
  }

  bool markPlace() {
    final text = paragraph;
    if (offset >= text.length && offset > 0) return false;
    var end = offset == 0 ? -1 : math.min(offset + 1, text.length);
    while (end > 0 &&
        end < text.length &&
        text.codeUnitAt(end - 1) < 0x2e80 &&
        !isSpeechSpace(text.codeUnitAt(end))) {
      end++;
    }
    _spoken = TtsWordProgress(
      paragraphIndex: index,
      startOffset: offset == 0 ? -1 : offset,
      endOffset: end,
    );
    return true;
  }

  void heard(int start, int end) {
    final starts = sentences;
    wordsHeard = sentenceAt(starts, start) == sentenceAt(starts, position)
        ? wordsHeard + 1
        : 1;
    _wordStart = start;
    _spoken = TtsWordProgress(
      paragraphIndex: index,
      startOffset: start,
      endOffset: end,
    );
  }

  List<int> get sentences {
    final text = paragraph;
    if (!identical(text, _sentencesOf)) {
      _sentencesOf = text;
      _starts = sentenceStarts(text);
    }
    return _starts;
  }

  String? _sentencesOf;
  List<int> _starts = const [0];

  (int, int)? get next {
    final starts = sentences;
    final at = sentenceAt(starts, position);
    if (at + 1 < starts.length) return (index, starts[at + 1]);
    return index + 1 < paragraphs.length ? (index + 1, 0) : null;
  }

  (int, int) previous({required bool begun}) {
    final starts = sentences;
    final at = sentenceAt(starts, position);
    if (begun) return (index, starts[at]);
    if (at > 0) return (index, starts[at - 1]);
    if (index == 0) return (0, 0);
    return (index - 1, sentenceStarts(paragraphs[index - 1]).last);
  }
}
