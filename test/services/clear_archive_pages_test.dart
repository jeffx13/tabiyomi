import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:path/path.dart' as p;

import '../support/test_paths.dart';

void main() {
  late Directory temp;
  setUp(() {
    temp = Directory(p.join(useTestFolders().path, 'tmp'))..createSync();
  });

  File file(String path) =>
      File(p.join(temp.path, path))..createSync(recursive: true);

  test("the last run's pages go, and nothing else in temp", () async {
    final last = file('archive_pages/live/abc/1.jpg');
    final older = file('archive_pages/xyz/2.jpg');
    final other = file('cacheimage/x');

    await setAsideArchivePages();
    await clearArchivePages();

    expect(last.existsSync(), isFalse);
    expect(older.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
    await clearArchivePages();
  });

  test('pages unpacked after launch survive the clearing', () async {
    file('archive_pages/live/abc/1.jpg');
    await setAsideArchivePages();
    final opened = file('archive_pages/live/def/1.jpg');

    await clearArchivePages();

    expect(opened.existsSync(), isTrue);
  });

  test('a closed reader leaves the last two archives unpacked', () async {
    await trimArchivePages();
    for (final name in ['b', 'c', 'a']) {
      file('archive_pages/live/$name/1.jpg');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    await trimArchivePages();

    final left = Directory(p.join(temp.path, 'archive_pages', 'live'));
    expect({for (final e in left.listSync()) p.basename(e.path)}, {'c', 'a'});
  });
}
