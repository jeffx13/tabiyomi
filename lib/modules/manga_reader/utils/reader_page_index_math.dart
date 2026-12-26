import 'package:mangayomi/services/reader/u_chap_data_preload.dart';

bool chapterEndShown(
  List<UChapDataPreload> pages,
  int first,
  int last, {
  required bool atEnd,
}) {
  final chapter = pages[first].chapter?.id;
  final lastPage = pages.lastIndexWhere(
    (page) => !page.isTransitionPage && page.chapter?.id == chapter,
  );
  if (lastPage < 0 || pages[lastPage].loadedHeight == null) return false;
  return last > lastPage || (last == lastPage && atEnd);
}

class DoublePageSpread {
  final int firstIndex;
  final int? secondIndex;

  const DoublePageSpread(this.firstIndex, [this.secondIndex]);

  bool get isSingle => secondIndex == null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DoublePageSpread &&
          runtimeType == other.runtimeType &&
          firstIndex == other.firstIndex &&
          secondIndex == other.secondIndex;

  @override
  int get hashCode => Object.hash(firstIndex, secondIndex);

  @override
  String toString() => 'DoublePageSpread($firstIndex, $secondIndex)';
}

class ReaderPageIndexMath {
  ReaderPageIndexMath({
    required this.isDoublePageActive,
    required this.singleFirst,
    required this.pages,
  });

  final bool isDoublePageActive;

  final bool singleFirst;

  final List<UChapDataPreload> pages;

  int get pageCount => pages.length;

  late final List<DoublePageSpread> spreads = isDoublePageActive
      ? buildSpreads(pages, singleFirst: singleFirst)
      : List.generate(pageCount, (i) => DoublePageSpread(i));

  static List<DoublePageSpread> buildSpreads(
    List<UChapDataPreload> pages, {
    bool singleFirst = false,
  }) {
    if (pages.isEmpty) return const [];

    final List<DoublePageSpread> result = [];
    int i = 0;
    final n = pages.length;

    while (i < n) {
      final current = pages[i];

      if (current.isTransitionPage) {
        result.add(DoublePageSpread(i));
        i++;
        continue;
      }

      final chapterId = current.chapter?.id;
      final int runStart = i;
      while (i < n &&
          !pages[i].isTransitionPage &&
          pages[i].chapter?.id == chapterId) {
        i++;
      }
      final int runEnd = i;

      int cIdx = runStart;
      if (singleFirst && cIdx < runEnd) {
        result.add(DoublePageSpread(cIdx));
        cIdx++;
      }

      while (cIdx < runEnd) {
        final p1 = pages[cIdx];
        if (_isPageWide(p1)) {
          result.add(DoublePageSpread(cIdx));
          cIdx++;
          continue;
        }

        if (cIdx + 1 < runEnd) {
          final p2 = pages[cIdx + 1];
          if (_isPageWide(p2)) {
            result.add(DoublePageSpread(cIdx));
            cIdx++;
          } else {
            result.add(DoublePageSpread(cIdx, cIdx + 1));
            cIdx += 2;
          }
        } else {
          result.add(DoublePageSpread(cIdx));
          cIdx++;
        }
      }
    }

    return result;
  }

  static bool _isPageWide(UChapDataPreload page) {
    if (page.isTransitionPage) return false;
    final w = page.loadedWidth;
    final h = page.loadedHeight;
    if (w != null && h != null && h > 0) {
      return w > h;
    }
    return false;
  }

  int pageViewToActualIndex(int pageViewIndex) {
    if (!isDoublePageActive) return pageViewIndex;
    if (pageCount == 0) return 0;

    final s = spreads;
    if (s.isEmpty) return 0;
    final clampedPv = pageViewIndex.clamp(0, s.length - 1);
    return s[clampedPv].firstIndex;
  }

  int actualToPageViewIndex(int actualIndex) {
    if (!isDoublePageActive) return actualIndex;
    if (pageCount == 0) return 0;

    final s = spreads;
    if (s.isEmpty) return 0;
    final clampedActual = actualIndex.clamp(0, pageCount - 1);

    for (int i = 0; i < s.length; i++) {
      final spread = s[i];
      if (spread.firstIndex == clampedActual ||
          spread.secondIndex == clampedActual) {
        return i;
      }
    }

    for (int i = s.length - 1; i >= 0; i--) {
      if (s[i].firstIndex <= clampedActual) return i;
    }
    return 0;
  }

  int lastActualIndexOnSpread(int actualIndex) {
    if (!isDoublePageActive || pageCount == 0) return actualIndex;
    final s = spreads;
    if (s.isEmpty) return actualIndex;
    final spread = s[actualToPageViewIndex(actualIndex)];
    return spread.secondIndex ?? spread.firstIndex;
  }

  int get pageViewPageCount {
    if (!isDoublePageActive) return pageCount;
    if (pageCount == 0) return 0;
    return spreads.length;
  }

  String chapterPageLabel(int pageInChapter, int? chapterId) {
    if (!isDoublePageActive) {
      return currentIndexLabel(pageInChapter);
    }
    final actual = pages.indexWhere(
      (p) =>
          !p.isTransitionPage &&
          p.chapter?.id == chapterId &&
          p.index == pageInChapter,
    );
    if (actual == -1) return "${pageInChapter + 1}";
    return currentIndexLabel(actual);
  }

  String currentIndexLabel(int index) {
    if (index < 0) return "1";
    if (!isDoublePageActive) return "${index + 1}";

    final pvIndex = actualToPageViewIndex(index);
    if (pvIndex >= spreads.length) return "${index + 1}";
    final spread = spreads[pvIndex];
    final first = pages[spread.firstIndex];
    if (first.isTransitionPage) return "";
    final p1 = (first.index ?? spread.firstIndex) + 1;
    final second = spread.secondIndex == null
        ? null
        : pages[spread.secondIndex!];
    if (second == null ||
        second.isTransitionPage ||
        second.chapter?.id != first.chapter?.id) {
      return "$p1";
    }
    return "$p1-${(second.index ?? spread.secondIndex!) + 1}";
  }
}
