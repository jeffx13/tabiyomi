import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/book_reader/book_texts.dart';
import 'package:mangayomi/services/local_books/epub_structure.dart';
import 'package:mangayomi/services/local_books/txt_book.dart';

import '../../support/test_paths.dart';

void main() {
  test('a file asked for twice at once is made once', () async {
    final dir = useTestFolders();
    final file = File('${dir.path}/Tale.txt')
      ..writeAsStringSync('Chapter 1\n\n${'A line.\n' * 200000}');
    final made = await Future.wait([
      for (var i = 0; i < 8; i++) asEpub(file.path),
    ]);
    expect(made.first, made.last);
    expect(File(made.first).existsSync(), isTrue);
  });

  test('only the copies of the last texts opened are kept', () async {
    final dir = useTestFolders();
    final texts = [
      for (var i = 0; i < 7; i++)
        File('${dir.path}/$i.txt')..writeAsStringSync('Chapter 1\n\nLine $i.'),
    ];
    final made = <String>[];
    for (final (i, text) in texts.indexed) {
      made.add(await asEpub(text.path));
      File(made.last).setLastModifiedSync(DateTime(2026, 1, 1 + i));
      if (i == 4) await asEpub(texts.first.path);
    }
    expect(
      [for (final path in made) File(path).existsSync()],
      [true, false, false, true, true, true, true],
    );
  });

  test('the voice reads on when the copy it reads from was cleared', () async {
    final dir = useTestFolders();
    final file = File('${dir.path}/Tale.txt')
      ..writeAsStringSync('Chapter 1\n\nHe left.\n\nChapter 2\n\nShe came.');
    final copy = await asEpub(file.path);
    final href = readEpubStructure(copy).spine.last.path;
    File(copy).parent.deleteSync(recursive: true);
    expect(
      await epubText(copy, href, madeFrom: file.path),
      contains('She came.'),
    );
  });

  test('chapters, volumes, title and author are found', () {
    final book = parseTxt(
      Uint8List.fromList(
        utf8.encode(
          '作者：某某\n\n第一卷 风起\n第一章 出门\n　　他走了。\n第一次见面，很好。\n'
          '第十二回 归来\n　　她笑了。\n番外 其一\n完。',
        ),
      ),
      '《长夜》',
    );
    expect((book.title, book.author, book.language), ('长夜', '某某', 'zh'));
    expect(
      [for (final s in book.sections) (s.title, s.depth)],
      [('长夜', 0), ('第一卷 风起', 0), ('第一章 出门', 1), ('第十二回 归来', 1), ('番外 其一', 1)],
    );
    expect(book.sections[2].paragraphs, ['他走了。', '第一次见面，很好。']);

    expect(txtDetails('《长夜》全集', const ['作者：某某']), ('长夜', '某某'));
    expect(txtDetails('《长夜》作者：甲', const ['作者：某某']), ('长夜', '甲'));
    expect(txtDetails('《长夜》某某', const []), ('长夜', '某某'));
  });

  test("a text's EPUB holds the chapters its structure names", () {
    final dir = testFolder();
    final file = File('${dir.path}/Tale.txt')
      ..writeAsStringSync(
        'Chapter 1\n\nA <b> & more.\n\nChapter 2\n\n'
        '${'Long line of a long chapter.\n' * 3000}',
      );
    final fromText = readEpubStructure(file.path);
    final epub = readEpubStructureFromBytes(txtToEpub(readTxt(file.path)));
    expect(
      [for (final c in epub.chapterRows) (c.id, c.name)],
      [for (final c in fromText.chapterRows) (c.id, c.name)],
    );
    expect(
      [for (final c in epub.chapterRows) c.name],
      ['Chapter 1', 'Chapter 2'],
    );
    expect(epub.spine.length, greaterThan(2));
    expect(epub.title, 'Tale');
  });
}
