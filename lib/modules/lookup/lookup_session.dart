import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/lookup/ask_answerers.dart';
import 'package:mangayomi/modules/lookup/book_lookup.dart';
import 'package:mangayomi/modules/lookup/dictionary.dart';
import 'package:mangayomi/modules/lookup/how_common.dart';
import 'package:mangayomi/modules/lookup/own_dictionaries.dart';
import 'package:mangayomi/modules/lookup/saved_word.dart';
import 'package:mangayomi/modules/lookup/lookup_sources.dart';
import 'package:mangayomi/modules/lookup/lookup_translate.dart';
import 'package:mangayomi/modules/lookup/translate_language.dart';
import 'package:mangayomi/modules/lookup/translations.dart';
import 'package:mangayomi/modules/lookup/wiktionary.dart';
import 'package:mangayomi/modules/lookup/word_lookup.dart';
import 'package:mangayomi/repositories/lookup_history_repository.dart';
import 'package:material_ui/material_ui.dart';

class LookupSubject {
  LookupSubject({
    required this.term,
    required this.text,
    required this.sentence,
    required this.sentenceAt,
    required this.lang,
    required this.fromBook,
  });

  final String term;

  final String text;

  final String sentence;

  final int? sentenceAt;
  final String lang;

  final bool fromBook;

  late final bool short = lookupIsShort(term);

  late final String language = isEnglish(lang, term)
      ? 'en'
      : isChinese(lang, term) && bookLanguage(lang) != 'zh'
      ? 'zh'
      : lang;
}

class LookupEntries {
  LookupEntries(this.s, this.o, {LookupEntries? was})
    : lookup = WordLookup(s.term, s.lang, o, was: was?.lookup);

  final LookupSubject s;
  final BookReaderOptions o;
  final WordLookup lookup;

  late final Future<WordEntry?> best = s.short
      ? lookup.best.then((a) => a?.entry)
      : Future.value();

  late final Future<PhraseEntry?> phrase = s.short && s.sentence.isNotEmpty
      ? phraseEntry(s.term, s.sentence, s.lang, o, place: s.sentenceAt)
      : Future.value();
}

class LookupTranslations {
  LookupTranslations(
    this.s,
    this.o, {
    required this.translator,
    required this.onSecond,
  }) : target = translateTarget(o);

  final LookupSubject s;
  final BookReaderOptions o;
  final String translator;

  String target;
  final VoidCallback onSecond;

  final _left = Completer<void>();

  bool kept = false;

  void leave() {
    if (!kept && !_left.isCompleted) _left.complete();
  }

  Future<Translated> _translate(
    String text, {
    String sentence = '',
    bool word = false,
    String focus = '',
    int? focusAt,
  }) {
    final asked = target;
    Future<Translated> into(String target) => translateWith(
      translator,
      text,
      lang: s.lang,
      target: target,
      o: o,
      sentence: sentence,
      word: word,
      focus: focus,
      focusAt: focusAt,
      stop: _left.future,
    );
    return into(asked).catchError(
      (Object _) {
        target = secondTarget(o)!;
        onSecond();
        return into(target);
      },
      test: (e) =>
          e is TranslateFailure &&
          e.kind == 'same' &&
          asked == translateTarget(o) &&
          secondTarget(o) != null,
    );
  }

  late final Future<Translated> word = _translate(
    s.short ? s.term : s.text,
    sentence: s.short ? s.sentence : '',
    word: s.short,
  )..then<void>((_) {}, onError: (_) => failed = true);

  bool failed = false;

  Future<Translated>? get sentence {
    if (!s.short || s.sentence.isEmpty) return null;
    return _sentence ??=
        (translator == 'ai'
              ? word.then(
                  (t) => Translated(
                    text:
                        t.sentence ??
                        (throw const TranslateFailure(
                          'ai',
                          'error',
                          detail: 'empty',
                        )),
                    by: 'ai',
                    word: t.word,
                  ),
                )
              : _translate(s.sentence, focus: s.term, focusAt: s.sentenceAt))
          ..ignore();
  }

  Future<Translated>? _sentence;
  bool get sentenceAsked => _sentence != null;

  Future<String?>? _here;

  Future<String?>? get here =>
      translator == 'ai' ? _here ??= (_meaningThere(o)..ignore()) : _here;

  void explain(BookReaderOptions now) {
    _here = _meaningThere(now)..ignore();
  }

  Future<String?> _meaningThere(BookReaderOptions by) =>
      s.short && s.sentence.isNotEmpty
      ? meaningHere(s.term, s.sentence, s.lang, target, by, stop: _left.future)
      : Future.value();

  late Future<bool> explainable = _explainable(o);

  Future<bool> _explainable(BookReaderOptions by) =>
      translator != 'ai' && s.short && s.sentence.isNotEmpty
      ? canExplain(by)
      : Future.value(false);

  void answererChanged(BookReaderOptions now) =>
      explainable = _explainable(now);
}

Future<String?> readingOf(
  LookupSubject s,
  Future<WordEntry?> shown,
  Future<WordEntry?> first, {
  required bool us,
}) async {
  String? reading(WordEntry? e) => e == null
      ? null
      : e.reading.isNotEmpty
      ? e.reading
      : switch (e.phonetic(us: us)) {
          final ipa? => '/$ipa/',
          null => null,
        };
  return reading(await shown) ??
      reading(await first) ??
      await lookupChannel<String>('readings', {
        'text': s.term,
        'lang': s.lang,
      }).then((r) => r, onError: (Object _) => null);
}

typedef CardSettings = ({
  String dictionaries,
  String translation,
  String accent,
  String service,
  String ranks,
});

CardSettings cardSettings(BookReaderOptions o) {
  final service = [
    askServiceId(o),
    o.askModels,
    o.askComputerUrl,
    o.aiUrl,
    o.aiModel,
  ].join(' ');
  return (
    dictionaries: '${o.dictionaryOrder} ${o.dictionariesOff}',
    translation: [
      o.translator,
      translateTarget(o),
      o.translateSecond,
      o.azureRegion,
      if (o.translator == 'ai') service,
    ].join(' '),
    accent: o.accent,
    service: service,
    ranks: '${o.ranksOff}',
  );
}

class LookupSession extends ChangeNotifier {
  LookupSession(this._ref);

  final WidgetRef _ref;

  late BookLookup lookup;

  late LookupSubject subject;
  late LookupEntries entries;
  late LookupTranslations translations;

  String? picked;

  String? _ownOrder;

  Future<String?> sound = Future.value();
  String? written;

  int? common;

  int? match;

  int gen = 0;

  String? _translator;

  bool _gone = false;

  bool get closed => _gone;

  BookReaderOptions get _o => _ref.read(bookReaderOptionsProvider);

  final _asked = <LookupTranslations>[];

  void leave() {
    for (final t in _asked) {
      t.leave();
    }
    _asked.clear();
  }

  @override
  void dispose() {
    _gone = true;
    leave();
    super.dispose();
  }

  void start(String term, {required bool fromBook}) {
    final l = lookup;
    final own = fromBook && term == l.term;
    gen++;
    _waitedOut = 0;
    picked = written = null;
    common = null;
    subject = LookupSubject(
      term: term,
      text: own ? l.text : term,
      sentence:
          !fromBook || l.sentence.isEmpty || lookupTerm(l.sentence) == term
          ? ''
          : l.sentence,
      sentenceAt: own ? l.termAt : null,
      lang: fromBook ? l.lang : 'en',
      fromBook: fromBook,
    );
    askTranslator();
    _askDictionaries();
    _tellHowCommon();
    if (subject.short) unawaited(_remember());
  }

  void _tellHowCommon() {
    final asked = gen;
    howCommon(subject.term, subject.lang, _o).then((step) {
      if (_gone || asked != gen || step == common) return;
      common = step;
      notifyListeners();
    });
  }

  Future<void> _remember() async {
    final (s, d, t) = (subject, entries, translations);
    final history = lookupHistoryRepository;
    await history.looked(s.term, s.lang);
    try {
      final entry = await d.best;
      var meaning = entry == null
          ? ''
          : entry.senses.isNotEmpty
          ? vocabularyMeaning(entry, null)
          : entry.sections.isNotEmpty
          ? appleMeaning(entry)
          : entry.blurb ?? '';
      if (entry == null &&
          !const {'deepl', 'azure', 'ai'}.contains(t.translator) &&
          !_gone) {
        meaning = (await t.word).text;
      }
      if (meaning.isEmpty) return;
      await history.looked(s.term, s.lang, meaning: meaning.split('\n').first);
    } catch (_) {}
  }

  void dictionariesChanged() {
    picked = null;
    _askDictionaries(again: true);
    _tellHowCommon();
    notifyListeners();
  }

  void _askDictionaries({bool again = false}) {
    final d = entries = LookupEntries(subject, _o, was: again ? entries : null);
    _hear();
    mark();
    unawaited(
      d.best.then((_) {
        if (!_gone && identical(d, entries)) notifyListeners();
      }),
    );
  }

  void retryDictionaries() {
    if (_gone) return;
    _askDictionaries(again: true);
    if (translations.failed) askTranslator();
    if (picked case final id?) _keepPick(id);
    notifyListeners();
  }

  void askTranslator() {
    final asked = gen;
    final o = _o;
    translations = LookupTranslations(
      subject,
      o,
      translator: _translator ?? o.translator,
      onSecond: () {
        if (!_gone && asked == gen) notifyListeners();
      },
    );
    _asked.add(translations);
  }

  void tryTranslator(String? by) {
    _translator = by;
    retryTranslation();
  }

  void retryTranslation() {
    _waitedOut = 0;
    askTranslator();
    notifyListeners();
  }

  int _waitedOut = 0;

  VoidCallback? get goOnTranslating => _waitedOut > 2
      ? null
      : () {
          if (_gone) return;
          final waited = _waitedOut + 1;
          retryTranslation();
          _waitedOut = waited;
        };

  void forgetTried() => _translator = null;

  String get subtitle {
    final s = subject;
    if (s.short) return written ?? '';
    final language = sourceLanguage(s.lang, s.text);
    return language.isEmpty ? '' : languageName(language);
  }

  String? get dictionary =>
      picked ?? entries.lookup.found?.id ?? entries.lookup.ids.firstOrNull;

  Future<WordEntry?> get entryShown => switch (picked) {
    final id? => entries.lookup.ask(id).then((a) => a.entry),
    null => entries.best,
  };

  void pick(String id) {
    if (id == dictionary) return;
    picked = id == entries.lookup.found?.id ? null : id;
    _hear();
    mark();
    _keepPick(id);
    notifyListeners();
  }

  void _keepPick(String id) {
    final group = dictionaryGroup(subject.lang, subject.term);
    entries.lookup.ask(id).then((a) {
      if (a.error != null || _gone || id != dictionary) return;
      _ref.read(bookReaderOptionsProvider.notifier).set((o) {
        o.dictionaryOrder = {
          ...o.dictionaryOrder,
          group: [
            id,
            ...{
              ...?o.dictionaryOrder[group],
              ...dictionaryGroups[group]!,
            }.where((other) => other != id),
          ],
        };
        _ownOrder = cardSettings(o).dictionaries;
      });
    });
  }

  void _hear() {
    final s = subject;
    if (!s.short) {
      sound = Future.value();
      return;
    }
    final heard = sound = readingOf(
      s,
      entryShown,
      entries.best,
      us: _o.accent == 'us',
    );
    heard.then((text) {
      if (_gone || !identical(heard, sound)) return;
      written = text;
      notifyListeners();
    });
  }

  /// Free translators only, this would use up a paid key's quota
  void mark() {
    match = null;
    final (d, on) = (entries, picked);
    final asked = on ?? d.lookup.ids.firstOrNull ?? '';
    if (!bilingualDictionaries.contains(asked) && !isOwnDictionary(asked) ||
        const {'deepl', 'azure', 'ai'}.contains(translations.translator) &&
            !translations.sentenceAsked) {
      return;
    }
    final shown = entryShown;
    translations.sentence?.then((t) async {
      final entry = await shown;
      if (entry == null || !entry.bilingual) return;
      final m = senseInContext(entry.senses, t.text);
      if (m == null || _gone || !identical(d, entries) || on != picked) return;
      match = m;
      notifyListeners();
    }, onError: (Object _) {});
  }

  void settingsChanged(CardSettings was, CardSettings now) {
    if (now.ranks != was.ranks || now.dictionaries != was.dictionaries) {
      _tellHowCommon();
    }
    if (now.dictionaries != was.dictionaries) {
      if (now.dictionaries != _ownOrder) {
        picked = null;
        _askDictionaries(again: true);
      }
      _ownOrder = null;
    } else if (now.accent != was.accent) {
      _hear();
    }
    if (now.translation != was.translation) {
      _translator = null;
      askTranslator();
    } else if (now.service != was.service) {
      translations.answererChanged(_o);
    }
  }

  void keysChanged() {
    if (const {'deepl', 'azure', 'ai'}.contains(translations.translator)) {
      askTranslator();
    } else {
      translations.answererChanged(_o);
    }
  }
}
