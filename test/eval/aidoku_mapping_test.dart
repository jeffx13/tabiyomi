import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/aidoku/aidoku_ext_dart.dart';
import 'package:mangayomi/eval/aidoku/mapping.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

void main() {
  test("a chapter's name tells its number, which the app reads from it", () {
    const small = 12.100000381469727;
    for (final (volume, number, title, name, read) in [
      (2.0, 12.0, 'The Beginning', 'Vol.2 Ch.12 - The Beginning', 12.0),
      (null, small, 'The Beginning', 'Ch.12.1 - The Beginning', 12.1),
      (null, 12.0, null, 'Chapter 12', 12.0),
      (2.0, 12.0, '', 'Vol.2 Ch.12', 12.0),
      (
        null,
        12.0,
        'Chapter 12: The Beginning',
        'Chapter 12: The Beginning',
        12.0,
      ),
      (null, 12.0, '100 Years', 'Ch.12 - 100 Years', 12.0),
      (null, 2.0, 'The 3rd Year', 'Ch.2 - The 3rd Year', 2.0),
      (null, null, 'Oneshot', 'Oneshot', null),
      (null, -1.0, 'Extra', 'Extra', null),
      (null, null, null, 'Chapter', null),
    ]) {
      final told = aidokuMangaOf(
        Manga(
          key: 'm',
          title: 'Book',
          chapters: [
            Chapter(
              key: 'c',
              title: title,
              chapterNumber: number,
              volumeNumber: volume,
            ),
          ],
        ),
        'm',
      ).chapters!.single;
      expect(told.name, name);
      expect(
        ChapterRecognition().rawSeasonAndNumber('Book', told.name!).$2,
        read,
        reason: name,
      );
    }
  });
}
