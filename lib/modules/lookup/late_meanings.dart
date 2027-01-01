import 'dart:async';

import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/lookup/lookup_session.dart';
import 'package:mangayomi/modules/lookup/saved_word.dart';
import 'package:mangayomi/modules/lookup/translations.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';
import 'package:mangayomi/utils/connectivity.dart';

class LateMeanings {
  LateMeanings(this._options, {this._offline = isOffline});

  final BookReaderOptions Function() _options;
  final Future<bool> Function() _offline;

  /// Ask for unknown words only once per run
  final _asked = <int>{};
  Future<void>? _running;

  StreamSubscription<void> watch() {
    unawaited(fill());
    return connectionBack.listen((_) => unawaited(fill()));
  }

  Future<void> fill() =>
      _running ??= _fill().whenComplete(() => _running = null);

  /// Wi-Fi may be there without internet
  Future<bool> _unreached(LookupEntries d, LookupTranslations t) async {
    bool gone(Object? error) =>
        error != null &&
        const {'network', 'timeout'}.contains(failureOf('', error).kind);
    return d.lookup.answers.values.any((a) => gone(a.error)) ||
        await t.word.then((_) => false, onError: gone);
  }

  Future<void> _fill() async {
    for (final word in vocabularyRepository.neverLookedUp()) {
      if (_asked.contains(word.id)) continue;
      if (await _offline()) return;
      final o = _options();
      final subject = LookupSubject(
        term: word.word,
        text: word.word,
        sentence: word.sentence == word.word ? '' : word.sentence,
        sentenceAt: null,
        lang: word.lang,
        fromBook: true,
      );
      final entries = LookupEntries(subject, o);
      final best = entries.best;
      final us = o.accent == 'us';
      final translations = LookupTranslations(
        subject,
        o,
        translator: o.translator,
        onSecond: () {},
      );
      await fillMeaning(
        word,
        lookUpMeaning(
          word,
          subject,
          translations,
          shown: best,
          sound: readingOf(subject, best, best, us: us),
          us: us,
        ),
      );
      if (word.meaning.isNotEmpty || !await _unreached(entries, translations)) {
        _asked.add(word.id!);
      }
    }
  }
}
