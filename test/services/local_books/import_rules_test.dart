import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/local_books/import_rules.dart';

void main() {
  group('seriesOf', () {
    test('volumes of one series are named by it', () {
      expect(seriesOf(['Title v01.epub', 'Title v02.epub']), 'Title');
      expect(
        seriesOf(['One Piece - Vol. 1.epub', 'One Piece - Vol. 12.epub']),
        'One Piece',
      );
      expect(seriesOf(['Title 1.epub', 'Title 2.epub']), 'Title');
      expect(
        seriesOf(['[Group] Title Volume 03 (Digital).epub', 'Title v04.epub']),
        'Title',
      );
      expect(seriesOf(['魔法使い 第1巻.epub', '魔法使い 第2巻.epub']), '魔法使い');
      expect(seriesOf(['三体 第一卷.epub', '三体 第十二卷.epub']), '三体');
      expect(seriesOf(['魔法使い 第１巻.epub', '魔法使い 第２巻.epub']), '魔法使い');
      expect(seriesOf(['【精校】活着（上）.txt', '活着（下）.txt']), '活着');
      expect(seriesOf(['平凡的世界 上册.epub', '平凡的世界 下册.epub']), '平凡的世界');
      expect(seriesOf(['【推しの子】 1.cbz', '【推しの子】 2.cbz']), '【推しの子】');
      expect(seriesOf(['【推しの子】第1巻.epub', '【推しの子】第2巻.epub']), '【推しの子】');
    });

    test('different books are not a series', () {
      expect(seriesOf(['Dune.epub', 'Emma.epub']), isNull);
      expect(seriesOf(['A 1.epub', 'B 2.epub']), isNull);
    });

    test('one file, or names that are only numbers, are not a series', () {
      expect(seriesOf(['Title v01.epub']), isNull);
      expect(seriesOf(['1.epub', '2.epub']), isNull);
    });

    test('case does not tell series apart', () {
      expect(seriesOf(['title v1.epub', 'TITLE v2.epub']), 'title');
    });
  });

  test('fileSafeName replaces what a file system refuses', () {
    expect(fileSafeName('Re:Zero / Vol?'), 'Re_Zero _ Vol_');
    expect(fileSafeName('  '), '_');
  });
}
