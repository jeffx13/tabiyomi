import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/modules/audiobook/book_text_files.dart';
import 'package:mangayomi/services/book_voice/book_voice.dart';

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('book_texts');
    BookVoice.instance.directory = dir;
  });
  tearDown(() {
    BookVoice.instance.directory = null;
    dir.deleteSync(recursive: true);
  });

  test('a picked file without lines leaves the book listened for', () async {
    final file = Chapter(id: 1, mangaId: 3, name: 'a', url: 'a.m4b');
    BookVoice.instance.keepBook(3, (
      name: 'Book',
      language: 'en-US',
      sentences: [(text: 'Hi.', paragraph: 0)],
    ));
    final empty = File('${dir.path}/a.srt')..writeAsStringSync('nothing here');
    final full = File('${dir.path}/b.lrc')..writeAsStringSync('[00:01.00]Hi.');
    Future<({bool bad, List<String> over})> pick(File picked) => keepBookTexts(
      [(path: picked.path, name: picked.uri.pathSegments.last)],
      files: [file],
      playing: file,
    );

    expect((await pick(empty)).bad, isTrue);
    expect(BookVoice.instance.hasBook(3), isTrue);
    expect((await pick(full)).bad, isFalse);
    expect(BookVoice.instance.hasBook(3), isFalse);
    expect(BookVoice.instance.text(file).text?.source, 'b.lrc');
  });

  test("a source's own text is there until one is picked", () async {
    final file = Chapter(id: 1, mangaId: 3, name: 'a', url: '/a');
    final sound = Video(
      'https://example.org/a.m4a',
      '',
      'https://example.org/a.m4a',
    );
    final given = Track(
      file: '1\n00:00:01,000 --> 00:00:02,000\n你好。\n',
      label: '文字稿',
    );
    final text = await bookTextOf(file, sound, given);
    expect((text?.source, text?.sentences.single.text), ('文字稿', '你好。'));

    final full = File('${dir.path}/b.lrc')..writeAsStringSync('[00:01.00]Hi.');
    BookVoice.instance.keepText(file, await readBookText(full.path));
    expect((await bookTextOf(file, sound, given))?.source, 'b.lrc');
    BookVoice.instance.keepText(file, null);
    expect((await bookTextOf(file, sound, given))?.source, '文字稿');
  });

  test(
    'subtitle files by other names go in order, none over another',
    () async {
      final files = [
        for (var i = 1; i <= 4; i++)
          Chapter(id: i, mangaId: 3, name: 'Track $i', url: 't$i.m4b'),
      ];
      Picked picked(String name, String words) {
        final file = File('${dir.path}/$name')
          ..writeAsStringSync('[00:01.00]$words');
        return (path: file.path, name: name);
      }

      final left = await keepBookTexts(
        [
          picked('c.lrc', 'Three.'),
          picked('a.lrc', 'One.'),
          picked('b.lrc', 'Two.'),
        ],
        files: files,
        playing: files[2],
      );

      String? of(Chapter file) => BookVoice.instance.text(file).text?.source;
      expect(
        [for (final file in files) of(file)],
        [null, null, 'a.lrc', 'b.lrc'],
      );
      expect(left.over, ['c.lrc']);
    },
  );
}
