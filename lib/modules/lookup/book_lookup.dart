import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/lookup/dictionary.dart';
import 'package:mangayomi/modules/lookup/lookup_sources.dart';
import 'package:mangayomi/modules/lookup/lookup_translate.dart';
import 'package:mangayomi/modules/lookup/word_lookup.dart';
import 'package:mangayomi/repositories/lookup_history_repository.dart';
import 'package:mangayomi/utils/platform_utils.dart';

typedef FoundIn = ({
  String title,
  String? source,
  String? link,
  String? chapterUrl,
  String? archivePath,
  String? cfi,
});

class BookLookup {
  BookLookup({
    required this.text,
    required Manga manga,
    required Chapter chapter,
    String? place,
    this.lang = '',
    this.sentence = '',
    this.sentenceAt,
    this.words = const [],
    this.lower = false,
    this.ask = false,
    this.top,
    this.bottom,
    this.paragraph = '',
    this.picture,
  }) : author = manga.author ?? '',
       book = (
         title: manga.name ?? '',
         source: manga.source,
         link: manga.link,
         chapterUrl: chapter.url,
         archivePath: chapter.archivePath,
         cfi: place,
       );

  BookLookup.typed(this.text, {String lang = ''})
    : lang = lang.isEmpty ? _langOf(text) : lang,
      sentence = '',
      sentenceAt = null,
      words = const [],
      lower = false,
      ask = false,
      top = null,
      bottom = null,
      paragraph = '',
      picture = null,
      author = '',
      book = (
        title: '',
        source: null,
        link: null,
        chapterUrl: null,
        archivePath: null,
        cfi: null,
      );

  static String _langOf(String text) =>
      RegExp(
        r'[\p{Script=Hiragana}\p{Script=Katakana}]',
        unicode: true,
      ).hasMatch(text)
      ? 'ja'
      : RegExp(r'\p{Script=Hangul}', unicode: true).hasMatch(text)
      ? 'ko'
      : '';

  BookLookup.fromPage(
    Map<String, dynamic> m, {
    required Manga manga,
    required Chapter row,
  }) : this(
         text: '${m['text'] ?? ''}',
         manga: manga,
         chapter: row,
         place: m['cfi'] as String?,
         lang: '${m['lang'] ?? ''}',
         sentence: '${m['context'] ?? ''}',
         sentenceAt: (m['contextAt'] as num?)?.toInt(),
         words: [...?(m['words'] as List?)?.whereType<String>()],
         lower: m['lower'] == true,
         ask: m['ask'] == true,
         top: (m['top'] as num?)?.toDouble(),
         bottom: (m['bottom'] as num?)?.toDouble(),
         paragraph: '${m['paragraph'] ?? ''}',
       );

  final String text;

  final String lang;
  final String sentence;

  final int? sentenceAt;

  final List<String> words;

  final bool lower;

  final bool ask;

  final double? top, bottom;

  final String paragraph, author;

  final FoundIn book;

  final Future<Uint8List?> Function()? picture;

  String get term => lookupTerm(text);

  int? get termAt => termPlace(text, sentenceAt);
}

Future<bool> appleDictionaryFirst(WidgetRef ref, BookLookup lookup) async {
  final o = ref.read(bookReaderOptionsProvider);
  final group = dictionaryGroup(lookup.lang, lookup.term);
  final on = dictionariesOn(o, group);
  if (!isIOS ||
      on.firstOrNull != 'apple' ||
      (group == 'other' || group == 'ja') && on.length > 1 ||
      !lookupIsShort(lookup.text) ||
      await appleDefinitionsInCard()) {
    return false;
  }
  if (await lookupChannel<bool>('hasDefinition', lookup.term) != true) {
    return false;
  }
  unawaited(lookupHistoryRepository.looked(lookup.term, lookup.lang));
  return true;
}

void prefetchLookup(
  String text,
  String sentence,
  String lang,
  BookReaderOptions o,
  String target, {
  int? at,
}) {
  final term = lookupTerm(text);
  if (term.isEmpty || !lookupIsShort(term)) return;
  void ignore(Object _) {}
  if (dictionaryFor(o, lang, term) case final first?) {
    unawaited(
      askDictionary(first, term, lang, o).then((_) {}, onError: ignore),
    );
  }
  if (sentence.isNotEmpty &&
      (o.lookupSide == 'translate' || isEnglish(lang, term)) &&
      !const {'deepl', 'azure', 'ai'}.contains(o.translator) &&
      translatorReady(o.translator, o)) {
    unawaited(
      translateWith(
        o.translator,
        sentence,
        lang: lang,
        target: target,
        o: o,
        focus: term,
        focusAt: termPlace(text, at),
      ).then((_) {}, onError: ignore),
    );
  }
}
