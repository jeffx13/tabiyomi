import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/main_view/current_kind.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';

import '../../support/test_db.dart';

void main() {
  test('the kind last looked at is there again after a start', () async {
    final db = await openTestDb();
    final first = ProviderContainer();
    first.read(currentKindProvider.notifier).set(ItemType.anime);
    await dbWriteQueue.run(() {});
    first.dispose();

    final next = ProviderContainer();
    addTearDown(next.dispose);
    expect(next.read(currentKindProvider), ItemType.anime);
    const order = ['/MangaLibrary', '/AnimeLibrary', '/updates'];
    expect(startLocation(order, const []), '/AnimeLibrary');
    expect(startLocation(order, const ['/AnimeLibrary']), '/MangaLibrary');
    expect(startLocation(const ['/updates', ...order], const []), '/updates');
    await db.close(deleteFromDisk: true);
  });
}
