typedef SpeechRun = ({int start, int end, bool quoted});

const _pairs = {
  '“': '”',
  '„': '“',
  '"': '"',
  '「': '」',
  '『': '』',
  '‹': '›',
  '«': '»',
};

final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _digit = RegExp(r'\d');
final _highQuote = RegExp('[“”]');

List<SpeechRun> dialogueRuns(String text) {
  final pairs = {..._pairs};
  // German and Danish reverse the guillemets: »so«
  for (final (open, close) in const [('«', '»'), ('‹', '›')]) {
    final first = text.indexOf(close);
    final other = text.indexOf(open);
    if (first >= 0 && (other < 0 || first < other)) {
      pairs.remove(open);
      pairs[close] = open;
    }
  }
  final quoted = <(int, int)>[];
  String? open, close;
  var from = 0, depth = 0;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (open == null) {
      if (!pairs.containsKey(c)) continue;
      if (c == '"' && i > 0 && _digit.hasMatch(text[i - 1])) continue;
      open = c;
      close = pairs[c];
      // German „so“, Polish „so”
      if (c == '„' && text.substring(i).contains(_highQuote)) {
        close = text[text.indexOf(_highQuote, i)];
      }
      from = i;
      depth = 1;
    } else if (c == close) {
      if (--depth == 0) {
        quoted.add((from, i + 1));
        open = null;
      }
    } else if (c == open) {
      depth++;
    }
  }
  if (open != null) quoted.add((from, text.length));

  final runs = <SpeechRun>[];
  bool silent(int start, int end) =>
      !_letter.hasMatch(text.substring(start, end));
  void add(int start, int end, bool speech) {
    if (start >= end) return;
    if (runs.lastOrNull case final last?
        when last.quoted == speech || silent(start, end)) {
      runs.last = (start: last.start, end: end, quoted: last.quoted);
    } else if (runs.lastOrNull case final last?
        when silent(last.start, last.end)) {
      runs.last = (start: last.start, end: end, quoted: speech);
    } else {
      runs.add((start: start, end: end, quoted: speech));
    }
  }

  var at = 0;
  for (final (start, end) in quoted) {
    add(at, start, false);
    add(start, end, true);
    at = end;
  }
  add(at, text.length, false);
  return runs.isEmpty ? [(start: 0, end: text.length, quoted: false)] : runs;
}
