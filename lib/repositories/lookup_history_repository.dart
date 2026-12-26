import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/looked_up_word.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/log/logger.dart';

class LookupHistoryRepository {
  Stream<List<LookedUpWord>> watch(int limit) =>
      isar.lookedUpWords.where().sortByAtDesc().limit(limit).live();

  Future<void> looked(String word, String lang, {String meaning = ''}) =>
      _write(() {
        if (settingsRepository.current.incognitoMode == true) return;
        final old = isar.lookedUpWords
            .where()
            .wordEqualTo(word)
            .findFirstSync();
        isar.writeTxnSync(
          () => isar.lookedUpWords.putSync(
            LookedUpWord(
              id: old?.id ?? Isar.autoIncrement,
              word: word,
              lang: lang,
              meaning: meaning.isEmpty ? old?.meaning ?? '' : meaning,
              at: DateTime.now().millisecondsSinceEpoch,
            ),
          ),
        );
      });

  Future<void> remove({required int until, int? id}) => _write(() {
    isar.writeTxnSync(() {
      final old = isar.lookedUpWords.filter().atLessThan(until, include: true);
      id == null ? old.deleteAllSync() : old.idEqualTo(id).deleteAllSync();
    });
  });

  Future<void> _write(void Function() write) => dbWriteQueue.run(() {
    try {
      write();
    } catch (e) {
      AppLogger.log('[lookup] history: $e');
    }
  });
}

LookupHistoryRepository lookupHistoryRepository = LookupHistoryRepository();
