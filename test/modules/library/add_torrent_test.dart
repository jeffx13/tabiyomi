import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/providers/add_torrent.dart';
import 'package:path/path.dart' as p;

import '../../support/picked_files.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';
import '../../support/titles.dart';

void main() {
  late Directory root;
  late Isar db;

  setUp(() async {
    root = useTestFolders();
    db = await openTestDb();
  });

  test("a torrent file is kept, not the picker's copy of it", () async {
    final picked = File(p.join(root.path, 'tmp', 'Show.torrent'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([0, 1, 2]);
    pickFiles([picked.path]);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(addTorrentFromUrlOrFromFileProvider(null).future);
    if (picked.existsSync()) picked.deleteSync();

    final chapter = db.chapters.where().findFirstSync()!;
    expect(File(chapter.archivePath!).readAsBytesSync(), [0, 1, 2]);
  });

  test('episodes added to a title leave its own cover, and lose only what '
      'their names end with', () async {
    final manga = testManga(id: 1, itemType: ItemType.anime)
      ..customCoverImage = [7];
    db.writeTxnSync(() => db.mangas.putSync(manga));
    final picked = File(p.join(root.path, 'tmp', 'My.movie 2.mkv.torrent'))
      ..createSync(recursive: true);
    pickFiles([picked.path]);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(addTorrentFromUrlOrFromFileProvider(manga).future);

    expect(db.mangas.getSync(1)!.customCoverImage, [7]);
    expect(db.chapters.where().findFirstSync()!.name, 'My.movie 2');
  });
}
