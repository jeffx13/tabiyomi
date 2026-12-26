import 'dart:async';

import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/lookup/ask_answerers.dart';
import 'package:mangayomi/modules/lookup/ask_services.dart';
import 'package:mangayomi/modules/lookup/dictionary.dart';
import 'package:mangayomi/modules/lookup/lookup_keys.dart';
import 'package:mangayomi/modules/lookup/lookup_sources.dart';
import 'package:mangayomi/modules/lookup/translations.dart';
import 'package:mangayomi/modules/lookup/google_translate.dart';
import 'package:mangayomi/modules/lookup/keyed_translators.dart';
import 'package:mangayomi/modules/lookup/ai_translator.dart';
import 'package:mangayomi/modules/lookup/wiktionary.dart';
import 'package:mangayomi/utils/platform_utils.dart';

Future<Translated> appleTranslate(
  String text,
  String lang,
  String target,
) async {
  if (!isIOS) throw const TranslateFailure('apple', 'unsupported');
  final r =
      await lookupChannel<Map<Object?, Object?>>('translate', {
        'text': text,
        'lang': bookLanguage(lang),
        'target': target,
      }).timeout(const Duration(seconds: 25)) ??
      const {};
  final translated = '${r['text'] ?? ''}'.trim();
  final source = '${r['source'] ?? ''}';
  if (translated.isNotEmpty) {
    return Translated(text: translated, by: 'apple', source: source);
  }
  final status = '${r['status'] ?? 'error'}';
  throw TranslateFailure(
    'apple',
    status == 'unknown' ? 'error' : status,
    detail: '${r['message'] ?? ''}',
    source: source,
  );
}

final _translations = <String, Future<Translated>>{};

Future<Translated> translateWith(
  String by,
  String text, {
  required String lang,
  required String target,
  required BookReaderOptions o,
  String sentence = '',
  bool word = false,
  String focus = '',
  int? focusAt,
  Future<void>? stop,
}) {
  final key = [
    by,
    target,
    lang,
    word,
    sentence,
    focus,
    focusAt,
    if (by == 'ai') ...[askConfig(o)?.url, askConfig(o)?.model],
    if (by == 'azure') o.azureRegion,
    text,
  ].join('\u0001');
  if (_translations[key] case final asked?) return asked;
  var pending = true;
  final asked = _translations[key] =
      () async {
            await LookupKeys.load();
            bool same(String language) =>
                language.isNotEmpty &&
                baseLanguage(language) == baseLanguage(target);
            var source = sourceLanguage(lang, text);
            if (same(source) && by != 'apple') {
              if (word || by == 'ai') {
                throw TranslateFailure(by, 'same', source: source);
              }
              source = '';
            }
            final t = await switch (by) {
              'apple' => appleTranslate(text, lang, target),
              'deepl' => deepl(
                text,
                target,
                key: LookupKeys.get(LookupKeys.deepl),
                source: source,
                context: word ? sentence : '',
              ),
              'azure' => azure(
                text,
                target,
                key: LookupKeys.get(LookupKeys.azure),
                region: o.azureRegion,
                source: source,
                word: word,
                at: focus.isEmpty
                    ? null
                    : findWord(text, focus, place: focusAt),
              ),
              'ai' => ai(
                text,
                target,
                config: askConfig(o),
                sentence: word ? sentence : '',
                stop: stop,
              ),
              _ => google(text, target, source: source, word: word),
            };
            // Models leave simplified/traditional as is, Apple converts
            final unchanged = by == 'ai' && !word && t.text == text.trim();
            if (unchanged || by != 'apple' && same(t.source)) {
              throw TranslateFailure(by, 'same', source: t.source);
            }
            return t;
          }()
          .whenComplete(() {
            pending = false;
            trimCache(_translations);
          })
          .catchError((Object e) {
            final failure = failureOf(by, e);
            if (failure.kind != 'same') _translations.remove(key);
            throw failure;
          });
  if (by == 'ai') {
    unawaited(
      stop?.then((_) {
        if (pending && identical(_translations[key], asked)) {
          _translations.remove(key);
        }
      }),
    );
  }
  return asked;
}

final _meanings = <String, Future<String?>>{};

Future<String?> meaningHere(
  String word,
  String sentence,
  String lang,
  String target,
  BookReaderOptions o, {
  Future<void>? stop,
}) async {
  if (sentence.isEmpty) return null;
  await LookupKeys.load();
  TranslateFailure? why;
  if (_explainsHere(o)) {
    try {
      final t = await translateWith(
        'ai',
        word,
        lang: lang,
        target: target,
        o: o,
        sentence: sentence,
        word: true,
        stop: stop,
      );
      return t.here;
    } on TranslateFailure catch (e) {
      if (e.kind == 'same') return null;
      why = e;
    }
  }
  final here = _deviceMayExplain(o)
      ? await _deviceMeaning(word, sentence, lang, target)
      : null;
  if (here == null && why != null) throw why;
  return here;
}

/// Keyless services allow two a minute, keep them for questions
bool _explainsHere(BookReaderOptions o) {
  final c = askConfig(o);
  return c != null &&
      c.ready &&
      (o.translator == 'ai' ||
          c.service.group != AiGroup.keyless ||
          !_deviceMayExplain(o));
}

bool _deviceMayExplain(BookReaderOptions o) =>
    isIOS && (o.askDeviceStandIn || askConfig(o) == null);

Future<bool> canExplain(BookReaderOptions o) async {
  await LookupKeys.load();
  return _explainsHere(o) ||
      _deviceMayExplain(o) && await deviceModelState() == 'available';
}

Future<String?> _deviceMeaning(
  String word,
  String sentence,
  String lang,
  String target,
) {
  final key = '$target|$lang|$word|$sentence';
  return _meanings[key] ??=
      lookupChannel<String>('explain', {
            'word': word,
            'sentence': sentence,
            'target': target,
            'lang': bookLanguage(lang),
          })
          .timeout(const Duration(seconds: 20))
          .then(
            (s) => s?.trim().isEmpty ?? true ? null : s!.trim(),
            onError: (Object _) => null,
          )
          .then((s) {
            if (s == null) _meanings.remove(key);
            return s;
          })
          .whenComplete(() => trimCache(_meanings));
}
