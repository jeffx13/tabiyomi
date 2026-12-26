import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/lookup/lookup_sources.dart';
import 'package:mangayomi/modules/lookup/own_dictionaries.dart';
import 'package:mangayomi/modules/lookup/word_ranks.dart';
import 'package:mangayomi/utils/log/logger.dart';

const _steps = [500, 1000, 2000, 3000, 5000, 7000, 10000, 15000, 20000];

int? rankStep(int rank) => _steps.where((step) => rank <= step).firstOrNull;

const rankedGroups = ['en', 'zh'];

Future<int?> howCommon(String word, String lang, BookReaderOptions o) async {
  final group = dictionaryGroup(lang, word);
  if (!rankedGroups.contains(group) || o.ranksOff.contains(group)) return null;
  try {
    var rank = (await WordRanks.of(group)).rankOf(word);
    if (rank == null) {
      for (final id in dictionaryList(o, group)) {
        if (!dictionaryOn(o, group, id) ||
            ownDictionaries.byId(id)?.ranks != true) {
          continue;
        }
        rank = (await ownDictionaries.reader(id))?.rankOf(word);
        if (rank != null) break;
      }
    }
    return rank == null ? null : rankStep(rank);
  } catch (e) {
    AppLogger.log('[lookup] how common: $e');
    return null;
  }
}
