library;

import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/chinese.dart';

int? _number(String text) =>
    int.tryParse(text) ?? ChapterRecognition.chineseNumber(text);

final _seasonMarks = [
  RegExp(r'第\s*([0-9零一二两兩三四五六七八九十]+)\s*[季期]'),
  RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)[ ._]+season\b', caseSensitive: false),
  RegExp(r'\bseason[ ._]*(\d{1,2})\b', caseSensitive: false),
  RegExp(r'\bS(\d{1,2})(?![0-9a-z])', caseSensitive: false),
];

(int?, String) seasonIn(String text) {
  for (final mark in _seasonMarks) {
    final said = mark.firstMatch(text);
    if (said != null) {
      return (
        _number(said[1]!),
        text.replaceRange(said.start, said.end, ' ').trim(),
      );
    }
  }
  return (null, text);
}

final _severalSeasons = RegExp(
  r'\bS(\d{1,2})\s*[-~]\s*S?(\d{1,2})(?![0-9a-z])',
  caseSensitive: false,
);

Set<int> seasonsIn(String name) => switch (_severalSeasons.firstMatch(name)) {
  null => const {},
  final m => {for (var n = int.parse(m[1]!); n <= int.parse(m[2]!); n++) n},
};

final _both = [
  RegExp(r'\bS(\d{1,2})[ ._-]*E(\d{1,4})(?!\d)', caseSensitive: false),
  RegExp(r'(?<!\d)(\d{1,2})x(\d{2,3})(?!\d)'),
];

final _episodeMarks = [
  RegExp(r'第\s*([0-9零一二两兩三四五六七八九十百]+)\s*[话話集回]'),
  RegExp(
    r'(?<![a-z])(?:episode|ep|e)[ ._]*(\d{1,4})(?!\d)',
    caseSensitive: false,
  ),
  RegExp(r'[ _]-[ _](\d{1,4})(?:v\d)?(?=[ _.\[(-]|$)'),
  RegExp(r'\[(\d{1,3})(?:v\d)?\]'),
  RegExp(r'#(\d{1,4})\b'),
  RegExp(
    r'(?<=^|[ _.])(\d{1,4})(?:v\d)?'
    r'(?=(?:[ _.]*(?:\[[^\]]*\]|\([^)]*\)))*'
    r'(?:\.[a-z-]{2,8}(?:[&_+][a-z-]{2,8})*)+$)',
    caseSensitive: false,
  ),
  RegExp(r'(?<=[一-鿿぀-ヿ])(\d{2,4})(?=\.[a-z]{3}$)'),
];

(int?, int?) numbersIn(String name) {
  if (seasonsIn(name).isNotEmpty) return (null, null);
  for (final mark in _both) {
    if (mark.firstMatch(name) case final m?) {
      return (int.parse(m[1]!), int.parse(m[2]!));
    }
  }
  final (season, rest) = seasonIn(name);
  for (final mark in _episodeMarks) {
    final said = mark.firstMatch(rest);
    if (said == null) continue;
    final number = _number(said[1]!);
    if (number != null && !(number >= 1900 && number < 2100)) {
      return (season, number);
    }
  }
  return (season, null);
}

String squashed(String text) =>
    simplified(text.toLowerCase())
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

bool namesShow(String file, Iterable<String> names) {
  final hay = squashed(file);
  for (final name in names) {
    final needle = squashed(name);
    if (needle.length < 2) continue;
    if (hay.contains(needle)) return true;
    if (needle.length < 4 || !RegExp(r'[぀-ヿ一-鿿]').hasMatch(needle)) {
      continue;
    }
    var at = 0, hit = 0;
    for (final c in needle.split('')) {
      final found = hay.indexOf(c, at);
      if (found >= 0 && (hit == 0 || found - at <= 1)) {
        hit++;
        at = found + 1;
      }
    }
    if (hit / needle.length >= 0.8) return true;
  }
  return false;
}

const _labels = {
  'zht': 'zh-Hant',
  'zhc': 'zh-Hant',
  'zh_bg': 'zh-Hant',
  '繁体': 'zh-Hant',
  '繁體': 'zh-Hant',
  'chinese (traditional)': 'zh-Hant',
  'chi': 'zh-Hans',
  'zho': 'zh-Hans',
  'zhe': 'zh-Hans',
  'zh': 'zh-Hans',
  '简体': 'zh-Hans',
  '簡體': 'zh-Hans',
  '双语': 'zh-Hans',
  'chinese (simplified)': 'zh-Hans',
  'eng': 'en',
  '英语': 'en',
  'english': 'en',
  'jpn': 'ja',
  '日语': 'ja',
  'japanese': 'ja',
  'kor': 'ko',
  '韩语': 'ko',
  'spa': 'es',
  'spl': 'es',
  'fre': 'fr',
  'fra': 'fr',
  'ger': 'de',
  'deu': 'de',
  'por': 'pt',
  'pob': 'pt',
  'ita': 'it',
  'rus': 'ru',
  'ara': 'ar',
  'ind': 'id',
  'tha': 'th',
  'vie': 'vi',
  'tur': 'tr',
  'hin': 'hi',
  'per': 'fa',
  'fas': 'fa',
  'pol': 'pl',
  'dut': 'nl',
  'nld': 'nl',
  'und': unknownLanguage,
  'mul': unknownLanguage,
};

const unknownLanguage = '?';

String languageOfLabel(String label, [String name = '']) {
  final l = label.toLowerCase().trim();
  final n = name.toLowerCase();
  // Bilingual files are often labeled English, check the name
  if ((l == '英语' || l == 'en' || l == 'eng') &&
      RegExp(r'chs|cht|简|繁|chi[_&]eng').hasMatch(n)) {
    return RegExp('cht|繁').hasMatch(n) ? 'zh-Hant' : 'zh-Hans';
  }
  if (_labels[l] case final known?) return known;
  if (RegExp(r'^[a-z]{2,3}$').hasMatch(l)) return l;
  if (RegExp(r'cht|繁|zh[-_]?(tw|hk|hant)|\.tc[.\]]').hasMatch(n)) {
    return 'zh-Hant';
  }
  if (RegExp(r'chs|简|zh[-_]?(cn|hans)|chinese|中文|\.sc[.\]]').hasMatch(n)) {
    return 'zh-Hans';
  }
  if (RegExp(r'(^|[/. _\[])(en|eng)([. _\]]|$)').hasMatch(n)) return 'en';
  if (RegExp(r'(^|[/. _\[])(ja|jpn|jp)([. _\[\]]|$)').hasMatch(n)) return 'ja';
  return unknownLanguage;
}

String originPattern(String name) => squashed(
  name
      .replaceFirst(RegExp(r'(\.[a-zA-Z&-]{2,8})+$'), '')
      .replaceAll(RegExp(r' \(\d+\)'), '')
      .replaceAll(RegExp(r'\d+'), ''),
);
