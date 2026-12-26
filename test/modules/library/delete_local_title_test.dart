import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/library/widgets/library_dialogs.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:path/path.dart' as p;

import '../../support/test_db.dart';
import '../../support/test_paths.dart';
import '../../support/titles.dart';

void main() {
  late Isar db;
  late Directory books;

  setUp(() async {
    useTestFolders();
    db = await openTestDb();
    books = testFolder();
    db.writeTxnSync(
      () => db.settings.putSync(
        db.settings.getSync(227)!
          ..namedLocalFolders = [LocalFolder(name: 'Books', path: books.path)],
      ),
    );
  });

  File at(String path) => File(p.joinAll([books.path, ...path.split('/')]));
  void write(List<String> paths) {
    for (final path in paths) {
      at(path).createSync(recursive: true);
    }
  }

  List<String> left() => [
    for (final entry in books.listSync(recursive: true))
      p.relative(entry.path, from: books.path).replaceAll(r'\', '/'),
  ]..sort();

  Manga local(String link, List<String> files) {
    final manga = testManga(id: 1, link: link, isLocalArchive: true);
    db.writeTxnSync(() {
      db.mangas.putSync(manga);
      for (final (i, file) in files.indexed) {
        db.chapters.putSync(
          Chapter(mangaId: 1, name: '$i', archivePath: file)
            ..manga.value = manga,
        );
      }
    });
    return db.mangas.getSync(1)!;
  }

  test("the title's own files go, and its folder once empty", () async {
    write([
      'Series/1.cbz',
      'Series/.1.cbz.icloud',
      'Series/Chapter 2/page.png',
      'Other/1.cbz',
    ]);
    final manga = local('Books/Series', [
      'Books/Series/1.cbz',
      'Books/Series/Chapter 2',
    ]);

    expect(await deleteLocalTitle(manga), isTrue);
    expect(left(), ['Other', 'Other/1.cbz']);
    expect(db.mangas.countSync(), 0);
  });

  test('a shared folder and what else is in it stay', () async {
    write(['Shared/mine.epub', 'Shared/theirs.epub']);
    final manga = local('Books/Shared', ['Books/Shared/mine.epub']);

    expect(await deleteLocalTitle(manga), isTrue);
    expect(left(), ['Shared', 'Shared/theirs.epub']);
  });

  test("an image folder outside the title's own folder stays", () async {
    write(['Series/1.cbz', 'Pictures/page.png']);
    final manga = local('Books/Series', [
      'Books/Series/1.cbz',
      'Books/Pictures',
    ]);

    expect(await deleteLocalTitle(manga), isTrue);
    expect(left(), ['Pictures', 'Pictures/page.png']);
  });

  test('a title with a file out of reach stays in the library', () async {
    write(['Series/1.cbz']);
    final manga = local('Books/Series', [
      'Books/Series/1.cbz',
      'Unplugged/Series/2.cbz',
    ]);

    expect(await deleteLocalTitle(manga), isFalse);
    expect(db.mangas.countSync(), 1);
    expect(db.chapters.countSync(), 2);
  });

  test("only an opened file's copy is discarded", () async {
    write(['Opened/1/book.epub', 'Series/book.epub']);

    await discardHandover(at('Opened/1/book.epub').path);
    await discardHandover(at('Series/book.epub').path);

    expect(left(), ['Opened', 'Series', 'Series/book.epub']);
  });
}
