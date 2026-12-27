import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/book_reader/book_page.dart';
import 'package:mangayomi/modules/lookup/dictionary.dart';
import 'package:mangayomi/modules/lookup/offline_dictionary.dart';
import 'package:mangayomi/modules/lookup/word_ranks.dart';
import 'package:mangayomi/providers/learning_provider.dart';
import 'package:mangayomi/utils/log/logger.dart';

class BookGlosses {
  BookGlosses(this.page, this.ref, {required this.changed});

  final BookPage page;
  final WidgetRef ref;
  final VoidCallback changed;

  static OfflineDictionaryFiles get files => OfflineDictionaryFiles.english;

  bool offered = false;
  bool _missed = false;

  Future<Object?> answer(List<Object?> words) async {
    final level = ref.read(learningProvider).hardWords;
    final dictionary = await files.dictionary;
    if (dictionary == null) {
      if (!_missed) {
        _missed = offered = true;
        changed();
      }
      return {'missing': true};
    }
    final ranks = await WordRanks.of('en');
    return {
      for (final w in words.cast<Map>())
        '${w['key']}':
            glossFor(
              '${w['word']}',
              kind: '${w['kind']}',
              first: w['first'] == true,
              level: level,
              rankOf: ranks.rankOf,
              entry: dictionary.lookup,
            ) ??
            '',
    };
  }

  Future<void> download() async {
    try {
      await files.download();
    } catch (e) {
      AppLogger.log('offline dictionary: $e', logLevel: LogLevel.warning);
      rethrow;
    }
    offered = false;
    changed();
    unawaited(page.call('glossAgain'));
  }

  void turned() => offered = offered && files.progress.value != null;

  void drop() {
    offered = false;
    changed();
  }

  void reset() => _missed = offered = false;
}

final _contraction = RegExp(r"(n't|'s|'re|'ve|'ll|'d|'m)$");

const _kinds = {
  'n': ['n', 'a', 'adj'],
  'v': ['v', 'vt', 'vi', 'aux'],
  'a': ['a', 'adj'],
  'ad': ['ad', 'adv'],
};

String? glossFor(
  String word, {
  required String kind,
  required bool first,
  required int level,
  required int? Function(String word) rankOf,
  required WordEntry? Function(String word) entry,
}) {
  var plain = word.replaceAll('’', "'");
  bool known(String w) => switch (rankOf(w)) {
    final rank? => rank <= level,
    null => false,
  };
  if (known(plain)) return null;
  plain = plain.replaceFirst(_contraction, '');
  if (plain.length < 3 || known(plain)) return null;
  if (plain.contains('-') && plain.split('-').every(known)) return null;
  final capital = plain[0] != plain[0].toLowerCase();
  if (capital && rankOf(plain) == null && !first) return null;
  final found = entry(plain);
  if (found == null) return null;
  final senses = found.senses;
  if (capital &&
      rankOf(plain) == null &&
      senses.any((s) => s.meaning.contains(RegExp('人名|地名|姓氏')))) {
    return null;
  }
  String partOf(DictSense s) => s.part.replaceAll('.', '');
  final form = found.form.isNotEmpty || senses.any((s) => s.of != null);
  final wanted =
      _kinds[kind] ??
      (form && RegExp(r'(ed|ing)$').hasMatch(plain) ? _kinds['v']! : const []);
  final fitting = [
    for (final part in wanted) ...senses.where((s) => partOf(s) == part),
  ];
  for (final sense in [...fitting, ...senses]) {
    final meaning = _short(sense.meaning);
    if (meaning != null) return meaning;
  }
  return null;
}

final _aside = RegExp(r'（[^）]*）|\([^)]*\)|\[[^\]]*\]|【[^】]*】|<[^>]*>|〈[^〉]*〉');
final _han = RegExp(r'\p{Script=Han}', unicode: true);

String? _short(String meaning) {
  final first = meaning
      .replaceAll(_aside, '')
      .split(RegExp('[，,；;、]'))
      .map((m) => m.trim())
      .where(_han.hasMatch)
      .firstOrNull;
  return first == null || first.length > 8 ? null : first;
}
