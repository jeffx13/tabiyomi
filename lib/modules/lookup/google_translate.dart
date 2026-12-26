import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/modules/lookup/lookup_http.dart';
import 'package:mangayomi/modules/lookup/translations.dart';
import 'package:mangayomi/modules/lookup/wiktionary.dart';

typedef MachineTranslation = ({
  String text,
  String? reading,
  String source,
  String? base,
  List<CandidateGroup> parts,
});

String googleLanguage(String code) => switch (code) {
  'zh-Hans' => 'zh-CN',
  'zh-Hant' => 'zh-TW',
  _ => code,
};

MachineTranslation parseGoogle(Map<String, dynamic> json) {
  final sentences = (json['sentences'] as List? ?? const []).whereType<Map>();
  final parts = <CandidateGroup>[];
  String? base;
  for (final d in (json['dict'] as List? ?? const []).whereType<Map>()) {
    base ??= d['base_form'] as String?;
    final terms = <Candidate>[
      for (final e in (d['entry'] as List? ?? const []).whereType<Map>())
        if ('${e['word'] ?? ''}'.trim() case final term when term.isNotEmpty)
          (
            term: term,
            back: [
              ...(e['reverse_translation'] as List? ?? const [])
                  .whereType<String>(),
            ],
          ),
    ];
    if (terms.isNotEmpty) {
      parts.add((part: '${d['pos'] ?? ''}', terms: terms));
    }
  }
  final reading = sentences
      .map((s) => s['translit'])
      .whereType<String>()
      .firstOrNull;
  return (
    text: sentences.map((s) => s['trans']).whereType<String>().join().trim(),
    reading: reading == null || reading.trim().isEmpty ? null : reading.trim(),
    source: '${json['src'] ?? ''}',
    base: base,
    parts: parts,
  );
}

final _google = <String, Future<MachineTranslation>>{};

Future<MachineTranslation> googleTranslate(
  String text,
  String target, {
  bool dictionary = false,
  String source = 'auto',
}) {
  final key = '$source|$target|$dictionary|$text';
  return _google[key] ??=
      () async {
        final body = await lookupGet(
          Uri.https('translate.googleapis.com', '/translate_a/single', {
            'client': 'gtx',
            'sl': source,
            'tl': googleLanguage(target),
            'dj': '1',
            'dt': ['t', 'rm', if (dictionary) 'bd'],
            'q': text,
          }),
        );
        if (body == null) throw const FormatException('Google: no answer');
        return parseGoogle(jsonDecode(body) as Map<String, dynamic>);
      }().whenComplete(() => trimCache(_google)).catchError((Object e) {
        _google.remove(key);
        throw e;
      });
}

/// Text goes in the URL, Chinese hits the limit at a few hundred chars
List<String> googlePieces(String text) {
  if (text.isEmpty) return [text];
  const chars = 1500, encoded = 6000;
  final ends = RegExp(r'[.!?。！？…\n]["”’)」』]*\s*');
  final spaces = RegExp(r'\s+');
  final pieces = <String>[];
  var rest = text;
  while (rest.isNotEmpty) {
    var end = rest.length > chars ? chars : rest.length;
    while (Uri.encodeQueryComponent(rest.substring(0, end)).length > encoded) {
      end = end * 3 ~/ 4;
    }
    if (end < rest.length) {
      final head = rest.substring(0, end);
      var at = 0;
      for (final pattern in [ends, spaces]) {
        for (final m in pattern.allMatches(head)) {
          if (m.end > end ~/ 2) at = m.end;
        }
        if (at > 0) break;
      }
      if (at > 0) {
        end = at;
      } else if (rest.codeUnitAt(end - 1) & 0xFC00 == 0xD800) {
        end--;
      }
    }
    pieces.add(rest.substring(0, end));
    rest = rest.substring(end);
  }
  return pieces;
}

Future<Translated> google(
  String text,
  String target, {
  String source = '',
  bool word = false,
}) async {
  final pieces = googlePieces(text);
  final done = <MachineTranslation>[];
  var from = source.isEmpty ? 'auto' : googleLanguage(source);
  for (final piece in pieces) {
    final MachineTranslation g;
    try {
      g = await googleTranslate(piece, target, dictionary: word, source: from);
    } catch (e) {
      throw failureOf('google', e);
    }
    if (baseLanguage(g.source) == baseLanguage(target)) {
      throw TranslateFailure('google', 'same', source: g.source);
    }
    if (from == 'auto' && g.source.isNotEmpty) from = g.source;
    done.add(g);
  }
  final first = done.first;
  return Translated(
    text: joinPieces(pieces, [for (final g in done) g.text]),
    by: 'google',
    reading: first.reading,
    source: first.source,
    parts: first.parts,
  );
}

@visibleForTesting
String joinPieces(List<String> pieces, List<String> said) => [
  for (final (i, piece) in pieces.indexed)
    said[i] + piece.substring(piece.trimRight().length),
].join().trim();

Future<List<String>> googleMany(
  List<String> texts,
  String target, {
  String source = '',
  Future<Translated> Function(String text, String target, {String source})
      translate =
      google,
}) async {
  Future<String> one(String text) async {
    try {
      return (await translate(text, target, source: source)).text;
    } on TranslateFailure catch (f) {
      if (f.kind == 'same') return '';
      rethrow;
    }
  }

  if (texts.length > 1) {
    try {
      final all = await translate(texts.join('\n'), target, source: source);
      final lines = all.text.split('\n');
      if (lines.length == texts.length) {
        return [for (final line in lines) line.trim()];
      }
    } on TranslateFailure catch (f) {
      if (f.kind != 'same') rethrow;
    }
  }
  return [for (final text in texts) await one(text)];
}
