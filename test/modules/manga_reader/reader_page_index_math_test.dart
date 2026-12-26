import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/modules/manga_reader/utils/reader_page_index_math.dart';

void main() {
  group('Chapter-Aware Double Page Spreads (ReaderPageIndexMath)', () {
    final ch1 = Chapter(id: 101, mangaId: 101, name: 'Chapter 1');
    final ch2 = Chapter(id: 102, mangaId: 102, name: 'Chapter 2');

    UChapDataPreload makePage(
      Chapter ch,
      int pageIdx,
      int index, {
      double? width,
      double? height,
    }) {
      final p = UChapDataPreload(ch, null, null, null, index, null, pageIdx);
      p.loadedWidth = width;
      p.loadedHeight = height;
      return p;
    }

    UChapDataPreload makeTransition(Chapter cur, Chapter next, int pageIdx) {
      return UChapDataPreload.transition(
        currentChapter: cur,
        nextChapter: next,
        mangaName: 'Test Manga',
        pageIndex: pageIdx,
      );
    }

    test('Odd-length chapter endpoint does NOT pair with transition page', () {
      final pages = [
        makePage(ch1, 0, 0),
        makePage(ch1, 1, 1),
        makePage(ch1, 2, 2),
        makeTransition(ch1, ch2, 3),
        makePage(ch2, 4, 0),
        makePage(ch2, 5, 1),
      ];

      final spreads = ReaderPageIndexMath.buildSpreads(pages);
      expect(spreads.length, 4);

      expect(spreads[0], const DoublePageSpread(0, 1));
      expect(spreads[1], const DoublePageSpread(2));
      expect(spreads[1].isSingle, isTrue);
      expect(spreads[2], const DoublePageSpread(3));
      expect(spreads[2].isSingle, isTrue);
      expect(spreads[3], const DoublePageSpread(4, 5));
    });

    test('Chapter-aware spreads with singleFirst = true', () {
      final pages = [
        makePage(ch1, 0, 0),
        makePage(ch1, 1, 1),
        makePage(ch1, 2, 2),
        makeTransition(ch1, ch2, 3),
        makePage(ch2, 4, 0),
        makePage(ch2, 5, 1),
      ];

      final spreads = ReaderPageIndexMath.buildSpreads(
        pages,
        singleFirst: true,
      );
      expect(spreads.length, 5);
      expect(spreads[0], const DoublePageSpread(0));
      expect(spreads[1], const DoublePageSpread(1, 2));
      expect(spreads[2], const DoublePageSpread(3));
      expect(spreads[3], const DoublePageSpread(4));
      expect(spreads[4], const DoublePageSpread(5));
    });

    test('Adjacent chapters without transition page never pair across chapter boundary', () {
      final pages = [makePage(ch1, 0, 0), makePage(ch2, 1, 0)];

      final spreads = ReaderPageIndexMath.buildSpreads(pages);
      expect(spreads.length, 2);
      expect(spreads[0], const DoublePageSpread(0));
      expect(spreads[1], const DoublePageSpread(1));
    });

    test(
      'ReaderPageIndexMath round-trip indexing with chapter transitions',
      () {
        final pages = [
          makePage(ch1, 0, 0),
          makePage(ch1, 1, 1),
          makePage(ch1, 2, 2),
          makeTransition(ch1, ch2, 3),
          makePage(ch2, 4, 0),
          makePage(ch2, 5, 1),
        ];

        final math = ReaderPageIndexMath(
          isDoublePageActive: true,
          singleFirst: false,
          pages: pages,
        );

        expect(math.pageViewPageCount, 4);

        expect(math.actualToPageViewIndex(0), 0);
        expect(math.actualToPageViewIndex(1), 0);
        expect(math.actualToPageViewIndex(2), 1);
        expect(math.actualToPageViewIndex(3), 2);
        expect(math.actualToPageViewIndex(4), 3);
        expect(math.actualToPageViewIndex(5), 3);

        expect(math.pageViewToActualIndex(0), 0);
        expect(math.pageViewToActualIndex(1), 2);
        expect(math.pageViewToActualIndex(2), 3);
        expect(math.pageViewToActualIndex(3), 4);

        expect(math.currentIndexLabel(0), '1-2');
        expect(math.currentIndexLabel(1), '1-2');
        expect(math.currentIndexLabel(2), '3');
        expect(math.currentIndexLabel(3), '');
        expect(math.currentIndexLabel(4), '1-2');
      },
    );

    test('Wide page (landscape spread) is isolated as a single spread', () {
      final pages = [
        makePage(ch1, 0, 0, width: 800, height: 1200),
        makePage(ch1, 1, 1, width: 2000, height: 1200),
        makePage(ch1, 2, 2, width: 800, height: 1200),
        makePage(ch1, 3, 3, width: 800, height: 1200),
      ];

      final spreads = ReaderPageIndexMath.buildSpreads(pages);
      expect(spreads.length, 3);
      expect(spreads[0], const DoublePageSpread(0));
      expect(spreads[0].isSingle, isTrue);
      expect(spreads[1], const DoublePageSpread(1));
      expect(spreads[1].isSingle, isTrue);
      expect(spreads[2], const DoublePageSpread(2, 3));
      expect(spreads[2].isSingle, isFalse);

      final math = ReaderPageIndexMath(
        isDoublePageActive: true,
        singleFirst: false,
        pages: pages,
      );

      expect(math.actualToPageViewIndex(0), 0);
      expect(math.actualToPageViewIndex(1), 1);
      expect(math.actualToPageViewIndex(2), 2);
      expect(math.actualToPageViewIndex(3), 2);

      expect(math.pageViewToActualIndex(0), 0);
      expect(math.pageViewToActualIndex(1), 1);
      expect(math.pageViewToActualIndex(2), 2);

      expect(math.currentIndexLabel(0), '1');
      expect(math.currentIndexLabel(1), '2');
      expect(math.currentIndexLabel(2), '3-4');
      expect(math.currentIndexLabel(3), '3-4');
    });

    test('the last page on a spread is its second page, or the lone one', () {
      final pages = [
        makePage(ch1, 0, 0),
        makePage(ch1, 1, 1),
        makePage(ch1, 2, 2),
        makeTransition(ch1, ch2, 3),
      ];
      ReaderPageIndexMath math(bool double) => ReaderPageIndexMath(
        isDoublePageActive: double,
        singleFirst: false,
        pages: pages,
      );

      expect(math(true).lastActualIndexOnSpread(0), 1);
      expect(math(true).lastActualIndexOnSpread(1), 1);
      expect(math(true).lastActualIndexOnSpread(2), 2);
      expect(math(true).lastActualIndexOnSpread(3), 3);
      expect(math(false).lastActualIndexOnSpread(0), 0);
    });
  });

  group('the page counter', () {
    final ch1 = Chapter(id: 101, mangaId: 1, name: 'Chapter 1');
    final ch2 = Chapter(id: 102, mangaId: 1, name: 'Chapter 2');
    List<UChapDataPreload> pagesOf(Chapter ch, int count, {int? wideAt}) => [
      for (var i = 0; i < count; i++)
        UChapDataPreload(ch, null, null, null, i, null, i)
          ..loadedWidth = i == wideAt ? 2000 : 1000
          ..loadedHeight = 1400,
    ];
    List<UChapDataPreload> twoChapters(int first, int second, {int? wideAt}) =>
        [
          ...pagesOf(ch1, first, wideAt: wideAt),
          UChapDataPreload.transition(
            currentChapter: ch1,
            nextChapter: ch2,
            mangaName: 'Manga',
            pageIndex: 0,
          ),
          ...pagesOf(ch2, second),
        ];

    for (final (name, pages, double, page, chapter, label) in [
      (
        'the next chapter pairs from its own first page',
        twoChapters(5, 8),
        true,
        5,
        102,
        '5-6',
      ),
      (
        'its first page is in its first spread',
        twoChapters(5, 8),
        true,
        0,
        102,
        '1-2',
      ),
      (
        'a wide page before it does not shift it',
        twoChapters(6, 6, wideAt: 2),
        true,
        2,
        102,
        '3-4',
      ),
      ('single pages keep their number', pagesOf(ch1, 4), false, 2, 101, '3'),
      (
        'a page not loaded falls back to its number',
        pagesOf(ch1, 4),
        true,
        9,
        999,
        '10',
      ),
    ]) {
      test(name, () {
        final math = ReaderPageIndexMath(
          isDoublePageActive: double,
          singleFirst: false,
          pages: pages,
        );
        expect(math.chapterPageLabel(page, chapter), label);
      });
    }
  });

  group('one chapter of pages not yet measured', () {
    List<UChapDataPreload> chapter(int count) {
      final ch = Chapter(id: 1, mangaId: 1, name: 'Chapter 1');
      return [
        for (var i = 0; i < count; i++)
          UChapDataPreload(ch, null, null, null, i, null, i),
      ];
    }

    ReaderPageIndexMath math(int count, {required bool singleFirst}) =>
        ReaderPageIndexMath(
          isDoublePageActive: true,
          singleFirst: singleFirst,
          pages: chapter(count),
        );

    test('single first page: spreads, mapping and labels', () {
      final m = math(7, singleFirst: true);
      expect(m.pageViewPageCount, 4);
      expect(m.actualToPageViewIndex(2), 1);
      expect(m.pageViewToActualIndex(3), 5);
      expect(m.currentIndexLabel(0), '1');
      expect(m.currentIndexLabel(2), '2-3');
      expect(m.currentIndexLabel(6), '6-7');
    });

    test('an odd last page is labelled alone', () {
      final m = math(5, singleFirst: false);
      expect(m.currentIndexLabel(4), '5');
      expect(m.currentIndexLabel(1), '1-2');
    });

    test('empty and off mode', () {
      expect(math(0, singleFirst: true).pageViewPageCount, 0);
      final off = ReaderPageIndexMath(
        isDoublePageActive: false,
        singleFirst: true,
        pages: chapter(9),
      );
      expect(off.pageViewToActualIndex(4), 4);
      expect(off.currentIndexLabel(4), '5');
    });
  });
}
