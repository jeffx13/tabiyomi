import 'package:mangayomi/modules/lookup/translations.dart';
import 'package:mangayomi/modules/lookup/wiktionary.dart';

typedef FormOf = ({String base, String form});

class DictSense {
  const DictSense(
    this.part,
    this.meaning, {
    this.definition = '',
    this.example,
    this.exampleMeaning,
    this.guide = '',
    this.level = '',
    this.of,
  });

  final String part;
  final String meaning;
  final String definition;
  final String? example;
  final String? exampleMeaning;
  final String guide;
  final String level;
  final FormOf? of;

  DictSense ofWord(FormOf? of) => DictSense(
    part,
    meaning,
    definition: definition,
    example: example,
    exampleMeaning: exampleMeaning,
    guide: guide,
    level: level,
    of: of,
  );
}

typedef StyledRun = ({String text, bool bold, bool italic, double scale});

typedef AppleSection = ({String name, List<StyledRun> runs});

class WordEntry {
  const WordEntry({
    required this.word,
    required this.source,
    this.base,
    this.form = '',
    this.uk,
    this.us,
    this.reading = '',
    this.senses = const [],
    this.english = const [],
    this.audioUk,
    this.audioUs,
    this.blurb,
    this.synonyms = const [],
    this.sections = const [],
    this.instead,
    this.suggestions = const [],
  });

  final String word;
  final String? base;
  final String form;

  final String? uk, us;

  final String reading;
  final List<DictSense> senses;
  final List<String> english;

  final String source;

  final String? audioUk, audioUs;

  final String? blurb;
  final List<String> synonyms;

  final List<AppleSection> sections;
  final String? instead;
  final List<String> suggestions;

  String? phonetic({bool us = false}) => us ? this.us ?? uk : uk ?? this.us;

  String? audio({bool us = false}) =>
      us ? audioUs ?? audioUk : audioUk ?? audioUs;

  bool get bilingual => senses.any((s) => s.meaning.isNotEmpty);

  bool get isEmpty => senses.isEmpty && sections.isEmpty && blurb == null;

  WordEntry copyWith({
    String? word,
    String? base,
    String? form,
    List<DictSense>? senses,
    String? instead,
  }) => WordEntry(
    word: word ?? this.word,
    source: source,
    base: base ?? this.base,
    form: form ?? this.form,
    uk: uk,
    us: us,
    reading: reading,
    senses: senses ?? this.senses,
    english: english,
    audioUk: audioUk,
    audioUs: audioUs,
    blurb: blurb,
    synonyms: synonyms,
    sections: sections,
    instead: instead ?? this.instead,
    suggestions: suggestions,
  );
}

String squeeze(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

String shortPart(String part) => switch (part.toLowerCase().trim()) {
  'noun' => 'n.',
  'verb' => 'v.',
  'adjective' => 'adj.',
  'adverb' => 'adv.',
  'preposition' => 'prep.',
  'conjunction' => 'conj.',
  'pronoun' => 'pron.',
  'determiner' => 'det.',
  'exclamation' || 'interjection' => 'int.',
  'phrasal verb' => 'phr. v.',
  'modal verb' => 'modal v.',
  'auxiliary verb' => 'aux.',
  'number' || 'numeral' => 'num.',
  'abbreviation' => 'abbr.',
  'idiom' => 'idiom',
  final other => other,
};

String partFamily(String part) => switch (part) {
  'vt.' || 'vi.' || 'phr. v.' || 'modal v.' || 'aux.' => 'v.',
  'a.' || 's.' => 'adj.',
  'ad.' => 'adv.',
  final p => p,
};

final hanScript = RegExp(r'\p{Script=Han}', unicode: true);

const _common = '的了是在和与地得着们一个这那之其也就都而及或被把';

int? senseInContext(List<DictSense> senses, String translation) {
  if (translation.isEmpty || senses.length < 2) return null;
  final text = translation.runes.toList();
  int score(String meaning) {
    var best = 0;
    final terms = meaning
        .replaceAll(RegExp('[（(]'), '；')
        .replaceAll(RegExp('[）)…]'), '')
        .split(RegExp('[；;，,、/]'));
    for (final term in terms) {
      final t = term.trim();
      if (t.isEmpty) continue;
      var run = 0;
      for (var i = 0; i < t.length; i++) {
        for (var j = t.length; j > i + run; j--) {
          if (translation.contains(t.substring(i, j))) {
            run = j - i;
            break;
          }
        }
      }
      final want = t.runes.where((r) => !_common.runes.contains(r)).toSet();
      final span = t.runes.length + 2;
      var near = 0;
      for (var i = 0; i < text.length; i++) {
        if (!want.contains(text[i])) continue;
        final seen = <int>{};
        for (var j = i; j < text.length && j < i + span; j++) {
          if (want.contains(text[j])) seen.add(text[j]);
        }
        if (seen.length > near) near = seen.length;
      }
      final s = (run >= 2 ? 2 * run : 0) + near;
      if (s > best) best = s;
    }
    return best;
  }

  var best = -1, top = 0, second = 0;
  for (final (i, s) in senses.indexed) {
    final v = score(s.meaning);
    if (v > top) {
      second = top;
      top = v;
      best = i;
    } else if (v > second) {
      second = v;
    }
  }
  return top >= 2 && top > second ? best : null;
}

bool isEnglish(String lang, String word) {
  final base = bookLanguage(lang);
  final latin = RegExp(r"^[A-Za-zÀ-ɏ][A-Za-zÀ-ɏ '’\-]*$").hasMatch(word.trim());
  if (base.isEmpty || const {'zh', 'ja', 'ko'}.contains(base)) return latin;
  return base == 'en' && !hasCjk(word);
}

final _kana = RegExp(
  r'[\p{Script=Hiragana}\p{Script=Katakana}]',
  unicode: true,
);

final _hangul = RegExp(r'\p{Script=Hangul}', unicode: true);

bool isChinese(String lang, String word) =>
    !const {'ja', 'ko'}.contains(bookLanguage(lang)) &&
    hanScript.hasMatch(word) &&
    !_kana.hasMatch(word) &&
    !_hangul.hasMatch(word);

/// iOS also searches Japanese dictionaries for Chinese words
WordEntry? appleEntryIn(WordEntry? entry, Set<String> languages) {
  if (entry == null) return null;
  final sections = entry.sections.where((s) {
    final text = s.runs.map((r) => r.text).join();
    final written = _kana.hasMatch(text)
        ? 'ja'
        : _hangul.hasMatch(text)
        ? 'ko'
        : hanScript.hasMatch(text)
        ? 'zh'
        : null;
    return written == null || languages.contains(written);
  }).toList();
  return sections.isEmpty
      ? null
      : WordEntry(word: entry.word, source: entry.source, sections: sections);
}

WordEntry? appleEntryOf(String word, List<Object?> payload) {
  final sections = <AppleSection>[
    for (final m in payload.whereType<Map>())
      (
        name: '${m['name'] ?? ''}',
        runs: [
          for (final r in (m['runs'] as List? ?? const []).whereType<Map>())
            (
              text: '${r['t'] ?? ''}',
              bold: r['b'] == true,
              italic: r['i'] == true,
              scale: (r['s'] as num?)?.toDouble() ?? 1,
            ),
        ],
      ),
  ].where((s) => s.runs.any((r) => r.text.trim().isNotEmpty)).toList();
  return sections.isEmpty
      ? null
      : WordEntry(word: word, source: 'apple', sections: sections);
}

(int, int)? findWord(String sentence, String word, {int? place}) {
  if (word.isEmpty) return null;
  final escaped = RegExp.escape(straightApostrophe(word));
  final text = straightApostrophe(sentence);
  final found = [
    ...RegExp(
      '(?<![\\p{L}\\p{N}])$escaped(?![\\p{L}\\p{N}])',
      caseSensitive: false,
      unicode: true,
    ).allMatches(text),
    ...RegExp(escaped, caseSensitive: false).allMatches(text),
  ];
  final m =
      found.where((m) => m.start == place).firstOrNull ?? found.firstOrNull;
  return m == null ? null : (m.start, m.end);
}

String straightApostrophe(String text) => text.replaceAll('’', "'");

String? possessiveStem(String word) {
  final m = RegExp(
    r"^(\S+)'s$",
    caseSensitive: false,
  ).firstMatch(straightApostrophe(word.trim()));
  final stem = m?[1];
  return stem == null ||
          stem.length < 2 ||
          _contracted.contains(stem.toLowerCase())
      ? null
      : stem;
}

const _contracted = {
  'it',
  'he',
  'she',
  'that',
  'there',
  'here',
  'what',
  'who',
  'where',
  'how',
  'when',
  'why',
  'let',
};

const _particles = {
  'about',
  'across',
  'ahead',
  'along',
  'apart',
  'around',
  'aside',
  'away',
  'back',
  'behind',
  'by',
  'down',
  'forth',
  'forward',
  'in',
  'off',
  'on',
  'out',
  'over',
  'round',
  'through',
  'together',
  'up',
};

const _thirdWords = {'with', 'to', 'of', 'on', 'for', 'from', 'at'};

final phrasalParticles = {..._particles, ..._thirdWords};

List<String> phrasesAt(String sentence, String word, {int? place}) {
  if (word.trim().contains(' ')) return const [];
  final at = findWord(sentence, word.trim(), place: place);
  if (at == null) return const [];
  final next = RegExp(r'^\s+([A-Za-z]+)(?:\s+([A-Za-z]+))?')
      .firstMatch(sentence.substring(at.$2));
  final first = next?[1]?.toLowerCase();
  if (first == null || !_particles.contains(first)) return const [];
  final second = next?[2]?.toLowerCase();
  final head = sentence.substring(at.$1, at.$2);
  return [
    if (second != null && _thirdWords.contains(second)) '$head $first $second',
    '$head $first',
  ];
}
