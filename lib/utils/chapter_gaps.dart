import 'dart:math';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

typedef ChapterNumberRange = ({int first, int last});

extension ChapterNumberRangeCount on List<ChapterNumberRange> {
  int get numberCount =>
      fold(0, (count, range) => count + range.last - range.first + 1);
}

List<ChapterNumberRange> missingNumberRanges(Iterable<double> numbers) {
  final present =
      numbers.where((n) => n >= 0).map((n) => n.floor()).toSet().toList()
        ..sort();
  final ranges = <ChapterNumberRange>[];
  for (var i = 1; i < present.length; i++) {
    if (present[i] - present[i - 1] > 1) {
      ranges.add((first: present[i - 1] + 1, last: present[i] - 1));
    }
  }
  return ranges;
}

Iterable<double> recognizedChapterNumbers(
  String mangaTitle,
  Iterable<Chapter> chapters,
) {
  final recognition = ChapterRecognition();
  return chapters
      .expand((c) => recognition.numbersOf(mangaTitle, c))
      .where((n) => n < ChapterRecognition.largestChapterNumber);
}

List<ChapterNumberRange> missingChapterNumberRanges(
  String mangaTitle,
  Iterable<Chapter> chapters,
) {
  final bySeason = _missingBySeason(mangaTitle, chapters);
  return [
    for (final season in bySeason.keys.toList()..sort()) ...bySeason[season]!,
  ];
}

Map<int, List<ChapterNumberRange>> _missingBySeason(
  String mangaTitle,
  Iterable<Chapter> chapters,
) {
  final recognition = ChapterRecognition();
  final bySeason = <int, List<double>>{};
  for (final chapter in chapters) {
    final (season, number) = recognition.seasonAndNumberOf(mangaTitle, chapter);
    if (number == null || number >= ChapterRecognition.largestChapterNumber) {
      continue;
    }
    (bySeason[season] ??= []).addAll(
      recognition.numbersOf(mangaTitle, chapter),
    );
  }
  return {
    for (final MapEntry(key: season, value: numbers) in bySeason.entries)
      season: missingNumberRanges(numbers),
  };
}

Map<int, List<ChapterNumberRange>> gapsBetweenRows(
  String mangaTitle,
  List<Chapter> listed,
  Iterable<Chapter> chapters,
) {
  final missing = _missingBySeason(mangaTitle, chapters);
  if (missing.values.every((ranges) => ranges.isEmpty)) return const {};
  final recognition = ChapterRecognition();
  final gaps = <int, List<ChapterNumberRange>>{};
  (int, int)? above;
  for (final chapter in listed) {
    final (season, number) = recognition.seasonAndNumberOf(mangaTitle, chapter);
    if (number == null || number >= ChapterRecognition.largestChapterNumber) {
      continue;
    }
    final at = number.floor();
    if (above case (final aboveSeason, final before)
        when aboveSeason == season && (at - before).abs() > 1) {
      final between = [
        for (final range in missing[season]!)
          if (range.first > min(at, before) && range.last < max(at, before))
            range,
      ];
      if (between.isNotEmpty) gaps[chapter.id!] = between;
    }
    above = (season, at);
  }
  return gaps;
}

List<ChapterNumberRange> missingNumbersBetween(
  String mangaTitle,
  Chapter from,
  Chapter to,
  Iterable<Chapter> chapters,
) {
  final recognition = ChapterRecognition();
  final (fromSeason, a) = recognition.seasonAndNumberOf(mangaTitle, from);
  final (toSeason, b) = recognition.seasonAndNumberOf(mangaTitle, to);
  const largest = ChapterRecognition.largestChapterNumber;
  if (a == null || b == null || a < 0 || b < 0) return const [];
  if (a >= largest || b >= largest) return const [];
  if (fromSeason != toSeason) return const [];
  final low = a.floor();
  final high = b.floor();
  if (high - low <= 1) return const [];
  final season = chapters.where(
    (c) => recognition.seasonAndNumberOf(mangaTitle, c).$1 == fromSeason,
  );
  final present = recognizedChapterNumbers(
    mangaTitle,
    season,
  ).map((n) => n.floor()).where((n) => n > low && n < high).toSet();
  return missingNumberRanges([
    low.toDouble(),
    ...present.map((n) => n.toDouble()),
    high.toDouble(),
  ]);
}

String formatChapterNumberRanges(List<ChapterNumberRange> ranges) => ranges
    .map(
      (r) => r.first == r.last
          ? '${r.first}'
          : r.last == r.first + 1
          ? '${r.first}, ${r.last}'
          : '${r.first}–${r.last}',
    )
    .join(', ');
