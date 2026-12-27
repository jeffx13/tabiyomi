import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/repositories/changed_part_repository.dart';

import '../support/test_db.dart';

void main() {
  test('two rows that had one id after another are both reported gone, and '
      'one put back takes only its own report with it', () async {
    final db = await openTestDb();
    db.writeTxnSync(() {
      db.syncPreferences.putSync(
        SyncPreference(syncId: 1)
          ..server = 'http://host'
          ..hostFingerprint = 'host',
      );
      for (final client in [11, 22, 22]) {
        changedPartRepository.recordRemoval(ActionType.removeWord, 5, client);
      }
    });
    List<int?> waiting() => [
      for (final part in changedPartRepository.getAll()) part.clientId,
    ];
    expect(waiting(), [11, 22]);
    db.writeTxnSync(
      () => changedPartRepository.withdraw(ActionType.removeWord, 5, 22),
    );
    expect(waiting(), [11]);
  });
}
