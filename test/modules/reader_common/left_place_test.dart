import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:mangayomi/repositories/db.dart';

import '../../support/test_db.dart';

void main() {
  setUp(openTestDb);

  test('a page looked at for a moment, nothing turned, is a glance', () {
    final left = LeftPlace();
    final chapter = Chapter(id: 1, mangaId: 1, name: 'Chapter 1');
    final next = Chapter(id: 2, mangaId: 1, name: 'Chapter 2');
    expect(left.glanced(chapter, 4, 0), isFalse);
    expect(left.glanced(chapter, 4, 8), isTrue);
    expect(left.glanced(chapter, 4, 30), isFalse);
    expect(left.glanced(chapter, 5, 1), isFalse);
    expect(left.glanced(next, 5, 0), isFalse);
  });

  testWidgets('an older place is not saved over another device\'s', (
    tester,
  ) async {
    final chapter = Chapter(id: 1, mangaId: 1, name: 'Chapter 1');
    final history = History(
      id: 1,
      mangaId: 1,
      chapterId: 1,
      date: '100',
      itemType: ItemType.manga,
    );
    isar.writeTxnSync(() {
      isar.chapters.putSync(chapter);
      isar.historys.putSync(history);
    });
    void elsewhere(String date) =>
        isar.writeTxnSync(() => isar.historys.putSync(history..date = date));
    final left = LeftPlace();
    Future<void> save(AppLifecycleState state, int page) async {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.runAsync(() => left.saved(chapter, page));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    await save(AppLifecycleState.resumed, 4);
    elsewhere('200');
    expect(left.overtaken(chapter, 4), isFalse);

    await save(AppLifecycleState.paused, 4);
    expect(left.overtaken(chapter, 4), isFalse);
    elsewhere('300');
    expect(left.overtaken(chapter, 4), isTrue);
    expect(left.overtaken(chapter, 5), isFalse);
    expect(left.overtaken(chapter, 4), isFalse);
  });
}
