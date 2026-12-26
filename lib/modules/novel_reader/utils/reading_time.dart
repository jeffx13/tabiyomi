const _wordsPerMinute = 230;
const _charsPerMinute = 500;

final _tags = RegExp(r'<[^>]*>');
final _entities = RegExp(r'&[a-zA-Z#0-9]+;');
final _cjk = RegExp(r'[぀-ヿ㐀-䶿一-鿿가-힯]');
final _words = RegExp(r'\S+');

double readingMinutes(String html) {
  final text = html.replaceAll(_tags, ' ').replaceAll(_entities, ' ');
  final cjk = _cjk.allMatches(text).length;
  return cjk > text.length / 4
      ? cjk / _charsPerMinute
      : _words.allMatches(text).length / _wordsPerMinute;
}

({int characters, int words}) textAmount(String html) {
  final text = html.replaceAll(_tags, ' ').replaceAll(_entities, ' ');
  final cjk = _cjk.allMatches(text).length;
  return cjk > text.length / 4
      ? (characters: cjk, words: 0)
      : (characters: 0, words: _words.allMatches(text).length);
}

bool isReadingPace(double pace) => pace >= 300 && pace <= 6000;

double learnPace(double pace, double characters, double seconds) {
  final read = seconds > 0 ? characters / seconds * 60 : 0.0;
  if (!isReadingPace(read)) return pace;
  return isReadingPace(pace) ? pace * 0.9 + read * 0.1 : read;
}

int minutesLeft(double total, double progress) {
  final left = total * (1 - progress.clamp(0.0, 1.0));
  return left <= 0 ? 0 : left.ceil();
}
