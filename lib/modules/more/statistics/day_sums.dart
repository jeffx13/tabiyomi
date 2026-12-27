import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';

enum Stretch { week, month, year }

List<DateTime> barsOf(Stretch stretch, DateTime today, int firstWeekday) {
  final DateTime(:year, :month, :day) = today;
  final back = (today.weekday % 7 - firstWeekday + 7) % 7;
  return switch (stretch) {
    Stretch.week => [
      for (var i = 0; i < 7; i++) DateTime(year, month, day - back + i),
    ],
    Stretch.month => [
      for (var i = 1; i <= DateTime(year, month + 1, 0).day; i++)
        DateTime(year, month, i),
    ],
    Stretch.year => [for (var i = 1; i <= 12; i++) DateTime(year, i)],
  };
}

bool onBar(ReadingDay row, DateTime bar, Stretch stretch) {
  final day = ReadingDay.dayOf(bar);
  return stretch == Stretch.year
      ? row.day ~/ 100 == day ~/ 100
      : row.day == day;
}

int daysInARow(Iterable<ReadingDay> rows, DateTime today) {
  final days = {
    for (final row in rows)
      if (row.seconds > 0) row.day,
  };
  DateTime before(DateTime d) => DateTime(d.year, d.month, d.day - 1);
  var day = days.contains(ReadingDay.dayOf(today)) ? today : before(today);
  var count = 0;
  while (days.contains(ReadingDay.dayOf(day))) {
    count++;
    day = before(day);
  }
  return count;
}

class TitleSum {
  TitleSum(this.last);

  ReadingDay last;
  int seconds = 0, characters = 0, words = 0;
  final episodes = <String>{};

  ItemType get itemType => last.itemType;
}

List<TitleSum> byTitle(Iterable<ReadingDay> rows) {
  final sums = <(ItemType, bool, String), TitleSum>{};
  for (final row in rows) {
    final sum = sums[(row.itemType, row.audio, row.name)] ??= TitleSum(row);
    if (row.day > sum.last.day) sum.last = row;
    sum
      ..seconds += row.seconds
      ..characters += row.characters
      ..words += row.words
      ..episodes.addAll(row.episodes);
  }
  return sums.values.toList()..sort((a, b) => b.seconds.compareTo(a.seconds));
}
