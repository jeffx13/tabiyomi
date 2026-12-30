import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/log/logger.dart';

import '../support/test_db.dart';
import '../support/test_paths.dart';

void main() {
  test('what is logged while the log is shared is kept', () async {
    useTestFolders();
    await openTestDb();
    await settingsRepository.update((s) => s.enableLogs = true);
    await AppLogger.init(StorageProvider().getDefaultDirectory);
    addTearDown(AppLogger.dispose);

    AppLogger.log('before');
    final shared = AppLogger.files();
    AppLogger.log('meanwhile');
    expect((await shared).single.readAsStringSync(), contains('before'));
    final later = await AppLogger.files();
    expect(later.single.readAsStringSync(), contains('meanwhile'));
  });
}
