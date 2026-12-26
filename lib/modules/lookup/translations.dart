import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mangayomi/modules/lookup/lookup_http.dart';
import 'package:mangayomi/modules/lookup/wiktionary.dart';

const translateLanguages = {
  'en': 'English',
  'zh-Hans': '简体中文',
  'zh-Hant': '繁體中文',
  'ja': '日本語',
  'ko': '한국어',
  'ar': 'العربية',
  'de': 'Deutsch',
  'es': 'Español',
  'fr': 'Français',
  'hi': 'हिन्दी',
  'id': 'Bahasa Indonesia',
  'it': 'Italiano',
  'nl': 'Nederlands',
  'pl': 'Polski',
  'pt': 'Português',
  'ru': 'Русский',
  'th': 'ไทย',
  'tr': 'Türkçe',
  'uk': 'Українська',
  'vi': 'Tiếng Việt',
  'bg': 'Български',
  'bn': 'বাংলা',
  'ca': 'Català',
  'cs': 'Čeština',
  'da': 'Dansk',
  'el': 'Ελληνικά',
  'fa': 'فارسی',
  'fi': 'Suomi',
  'he': 'עברית',
  'hr': 'Hrvatski',
  'hu': 'Magyar',
  'ms': 'Bahasa Melayu',
  'no': 'Norsk',
  'ro': 'Română',
  'sk': 'Slovenčina',
  'sr': 'Српски',
  'sv': 'Svenska',
  'ta': 'தமிழ்',
  'ur': 'اردو',
};

typedef Candidate = ({String term, List<String> back});

typedef CandidateGroup = ({String part, List<Candidate> terms});

class Translated {
  const Translated({
    required this.text,
    required this.by,
    this.reading,
    this.source = '',
    this.parts = const [],
    this.word,
    this.here,
    this.sentence,
  });

  final String text;
  final String by;
  final String? reading;
  final String source;
  final List<CandidateGroup> parts;
  final String? word;
  final String? here;

  final String? sentence;
}

class TranslateFailure implements Exception {
  const TranslateFailure(
    this.by,
    this.kind, {
    this.detail = '',
    this.source = '',
  });

  final String by;
  final String kind;
  final String detail;
  final String source;

  @override
  String toString() =>
      'TranslateFailure($by, $kind${detail.isEmpty ? '' : ', $detail'})';
}

TranslateFailure failureOf(String by, Object e) => switch (e) {
  TranslateFailure() => e,
  LookupStatusException(:final status) => failureOfStatus(by, status),
  TimeoutException() => TranslateFailure(by, 'timeout'),
  SocketException() ||
  HttpException() ||
  http.ClientException() => TranslateFailure(by, 'network', detail: '$e'),
  _ => TranslateFailure(by, 'error', detail: '$e'),
};

String dictionaryFailureKind(Object? e) => switch (e) {
  LookupStatusException(:final status)
      when const {401, 403, 429}.contains(status) =>
    'blocked',
  TimeoutException() => 'timeout',
  LookupPageChanged() => 'unreadable',
  LookupStatusException() ||
  SocketException() ||
  HttpException() ||
  http.ClientException() => 'network',
  _ => 'unreadable',
};

TranslateFailure failureOfStatus(String by, int status, [String body = '']) {
  final detail = 'HTTP $status';
  // Quota used up: Azure answers 403, DeepL 456
  if (status == 429 ||
      status == 456 ||
      status == 402 ||
      (status == 403 && by == 'azure')) {
    return TranslateFailure(by, 'quota', detail: detail);
  }
  if (status == 401 || status == 403) {
    return TranslateFailure(by, 'auth', detail: detail);
  }
  final said = body.trim();
  return TranslateFailure(
    by,
    'error',
    detail: said.isEmpty
        ? detail
        : '$detail ${said.length > 200 ? said.substring(0, 200) : said}',
  );
}

/// Books often claim English when they aren't
String sourceLanguage(String lang, String text) {
  final code = bookLanguage(lang);
  if (code.isEmpty) return '';
  return hasCjk(text) == const {'zh', 'ja', 'ko'}.contains(code) ? code : '';
}

bool hasCjk(String text) => RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
  unicode: true,
).hasMatch(text);

(int, int)? findTranslation(
  String translation,
  List<CandidateGroup> parts, {
  List<String?> words = const [],
}) {
  for (final w in words) {
    final t = w?.trim() ?? '';
    if (t.isEmpty) continue;
    final at = translation.indexOf(t);
    if (at >= 0) return (at, at + t.length);
  }
  (int, int)? best;
  for (final p in parts) {
    for (final c in p.terms) {
      final t = c.term.trim();
      if (t.isEmpty) continue;
      final at = translation.indexOf(t);
      if (at >= 0 && (best == null || t.length > best.$2 - best.$1)) {
        best = (at, at + t.length);
      }
    }
  }
  return best;
}

List<CandidateGroup> sentenceFirst(
  List<CandidateGroup> parts,
  String translation,
) {
  if (translation.isEmpty) return parts;
  int? gi, ti;
  var longest = 0;
  for (final (g, p) in parts.indexed) {
    for (final (t, c) in p.terms.indexed) {
      if (c.term.length > longest && translation.contains(c.term)) {
        (gi, ti, longest) = (g, t, c.term.length);
      }
    }
  }
  if (gi == null || ti == null) return parts;
  final group = parts[gi];
  return [
    (
      part: group.part,
      terms: [
        group.terms[ti],
        for (final (i, c) in group.terms.indexed)
          if (i != ti) c,
      ],
    ),
    for (final (g, p) in parts.indexed)
      if (g != gi) p,
  ];
}
