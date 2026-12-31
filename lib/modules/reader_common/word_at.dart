import 'dart:math';

final _unspaced = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff々]');

final _letter = RegExp(r"[\p{L}\p{M}\p{N}'’\-]", unicode: true);

bool isLetterAt(String text, int at) =>
    at >= 0 && at < text.length && _letter.hasMatch(text[at]);

Future<(int, int)?> wordIn(
  String text,
  int at, {
  required Future<String?> Function(String text, int at) segment,
}) async {
  bool letter(int i) => isLetterAt(text, i);
  var place = at;
  for (var far = 1; !letter(place) && far < text.length; far++) {
    place = letter(at - far) ? at - far : at + far;
  }
  if (!letter(place)) return null;
  if (_unspaced.hasMatch(text[place])) {
    final word = await segment(text, place);
    if (word != null && word.isNotEmpty) {
      for (var s = max(0, place - word.length + 1); s <= place; s++) {
        if (text.startsWith(word, s)) return (s, s + word.length);
      }
    }
    return (place, place + 1);
  }
  bool spaced(int i) => letter(i) && !_unspaced.hasMatch(text[i]);
  var start = place, end = place + 1;
  while (spaced(start - 1)) {
    start--;
  }
  while (spaced(end)) {
    end++;
  }
  return (start, end);
}
