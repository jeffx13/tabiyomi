import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/utils/utils.dart';

import '../support/test_db.dart';
import '../support/titles.dart';

void main() {
  test('a source is found by id, else by name and language', () async {
    final db = await openTestDb();
    db.writeTxnSync(
      () => db.sources.putAllSync([
        Source(id: 1, name: 'One', lang: 'en', sourceCode: 'a', isAdded: false),
        Source(id: 2, name: 'Two', lang: 'en', sourceCode: 'b', isAdded: true),
        Source(id: 3, name: 'Two', lang: 'ja', sourceCode: 'c', isAdded: true),
      ]),
    );
    int? found(String name, int? id, {bool installedOnly = false}) =>
        getSource('en', name, id, installedOnly: installedOnly)?.id;

    expect(found('Two', 1), 1);
    expect(found('two', 9), 2);
    expect(found('Two', null), 2);
    expect(found('One', 1, installedOnly: true), isNull);
    expect(found('Two', 1, installedOnly: true), 2);
    expect(found('Gone', 9), isNull);
  });

  test('a title is never given a namesake of another kind', () async {
    final db = await openTestDb();
    Source source(int id, ItemType kind) => Source(
      id: id,
      name: 'Demo',
      lang: 'en',
      sourceCode: 'a',
      itemType: kind,
      isAdded: true,
    );
    db.writeTxnSync(() => db.sources.putSync(source(1, ItemType.manga)));
    final show = testManga(itemType: ItemType.anime, sourceId: 1);
    expect(sourceOf(show), isNull);
    db.writeTxnSync(() => db.sources.putSync(source(2, ItemType.anime)));
    expect(sourceOf(show)?.id, 2);
    expect(sourceOf(testManga(sourceId: 9))?.id, 1);
  });
}
