library;

import 'package:collection/collection.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

String normalizeTitle(String title) =>
    _foldWidthAndAccents(title.toLowerCase())
        .replaceAll(RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true), ' ')
        .trim();

const _accentSource = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
const _accentTarget = 'aaaaaaceeeeiiiinooooouuuuyy';

String _foldWidthAndAccents(String text) {
  final out = StringBuffer();
  for (final unit in text.runes) {
    if (unit == 0x3000) {
      out.write(' ');
    } else if (unit >= 0xFF01 && unit <= 0xFF5E) {
      out.writeCharCode(unit - 0xFEE0);
    } else if (unit >= 0x300 && unit <= 0x36F) {
      continue;
    } else {
      final accent = _accentSource.indexOf(String.fromCharCode(unit));
      out.write(accent < 0 ? String.fromCharCode(unit) : _accentTarget[accent]);
    }
  }
  return out.toString();
}

typedef ShowKey = ({String name, int season, int part});

const _ordinal = '([0-9]+|[一二三四五六七八九十]+)';
final _partMark = RegExp(
  '第\\s*$_ordinal\\s*(?:部分|クール)|\\bpart[ .]*([0-9]+)',
  caseSensitive: false,
);
final _seasonMark = RegExp(
  '第\\s*$_ordinal\\s*[季期部]|\\bs(?:eason)?\\s*([0-9]+)\\b|'
  '\\b([0-9]+)(?:st|nd|rd|th) season',
  caseSensitive: false,
);

final _dubMark = RegExp(
  r'\s*(?:(?:中文配音|国语|國語|日语|日語|粤语|粵語|普通话|中配|日配)版?|'
  r'[(\[（【]\s*(?:中文配音|国语|國語|日语|日語|粤语|粵語|普通话|中配|日配|'
  r'dub(?:bed)?|sub(?:bed)?|uncensored|tv)版?\s*[)\]）】])\s*$',
  caseSensitive: false,
);

String withoutDub(String title) {
  final name = title.replaceFirst(_dubMark, '').trim();
  return name.isEmpty ? title : name;
}

String withoutSeason(String title) =>
    withoutDub(title)
        .replaceAll(_partMark, ' ')
        .replaceAll(_seasonMark, ' ')
        .replaceAll(RegExp(r'[(\[（【]\s*[)\]）】]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

int ordinalIn(Match match) {
  final text = [for (var i = 1; i <= match.groupCount; i++) match[i]]
      .nonNulls
      .first;
  return int.tryParse(text) ?? ChapterRecognition.chineseNumber(text);
}

ShowKey showKey(String title) {
  var season = 1, part = 1;
  final name = _foldWidthAndAccents(withoutDub(title).toLowerCase())
      .replaceAllMapped(_partMark, (m) {
        part = ordinalIn(m);
        return ' ';
      })
      .replaceAllMapped(_seasonMark, (m) {
        season = ordinalIn(m);
        return ' ';
      });
  return (
    name: normalizeTitle(name).replaceAll(' ', ''),
    season: season,
    part: part,
  );
}

final _romanised = RegExp(
  '^(?:(?:(?:(?:zh|ch|sh|[bpmfdtnlgkhjqxrzcsyw])?'
  '(?:iang|iong|uang|ang|eng|ing|ong|ian|iao|uai|uan|ai|ei|ao|ou|an|en|in|un|'
  'ia|ie|iu|ua|ue|ui|uo|[aeiouv])|er)+)|(?:(?:k?k|s?s|t?t|z?z|j?j|p?p|'
  't?ch|s?sh|t?ts|k?ky|p?py|[nhmrgjb]y|[nhmyrwgdbfv])?[aeiou]h?|'
  "n'?|m(?=[bp]))+)\$",
);

const _markWords = {
  'season',
  'movie',
  'movies',
  'part',
  'special',
  'specials',
  'tv',
  'ova',
  'ona',
  'nd',
  'rd',
  'th',
  'st',
  'the',
  'vs',
};

String? englishNameIn(Iterable<String> names) => names.firstWhereOrNull((name) {
  if (_otherScript.hasMatch(name)) return false;
  final words = [
    for (final word in RegExp('[a-z]+').allMatches(name.toLowerCase()))
      if (word[0]!.length > 1 && !_markWords.contains(word[0])) word[0]!,
  ];
  final english = words.where((word) => !_romanised.hasMatch(word)).length;
  return english > 0 && english * 3 >= words.length;
});

final _otherScript = RegExp(r'[^\x00-\x7F‘’“”–—…×★☆♡]');

List<String> _tokens(String normalized) =>
    normalized.split(' ').where((t) => t.isNotEmpty).toList();

double titleSimilarity(String a, String b) {
  final left = normalizeTitle(a);
  final right = normalizeTitle(b);
  if (left.isEmpty || right.isEmpty) return 0;
  if (left == right) return 1;

  final leftTokens = _tokens(left).toSet();
  final rightTokens = _tokens(right).toSet();
  if (leftTokens.isEmpty || rightTokens.isEmpty) return 0;

  final shared = leftTokens.intersection(rightTokens).length;
  if (shared == 0) return 0;
  return shared / leftTokens.union(rightTokens).length;
}

int? bestTitleMatch(
  String query,
  List<List<String>> candidates, {
  double floor = 0.5,
}) {
  var bestIndex = -1;
  var bestScore = 0.0;

  for (var i = 0; i < candidates.length; i++) {
    for (final title in candidates[i]) {
      final score = titleSimilarity(query, title);
      if (score > bestScore) {
        bestScore = score;
        bestIndex = i;
      }
    }
  }

  return bestScore >= floor ? bestIndex : null;
}

Object showIdentity(String? name) {
  final key = showKey(name ?? '');
  return key.name.isEmpty ? name ?? '' : key;
}
