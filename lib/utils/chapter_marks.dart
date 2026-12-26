library;

import 'package:mangayomi/l10n/generated/app_localizations.dart';

typedef ChapterMark = (String, int);

int chapterAt(List<ChapterMark> marks, Duration at) {
  var current = 0;
  for (var i = 1; i < marks.length; i++) {
    if (marks[i].$2 > at.inMilliseconds) break;
    current = i;
  }
  return current;
}

(Duration, Duration) chapterSpan(
  List<ChapterMark> marks,
  int index,
  Duration length,
) => (
  index == 0 ? Duration.zero : Duration(milliseconds: marks[index].$2),
  index + 1 < marks.length
      ? Duration(milliseconds: marks[index + 1].$2)
      : length,
);

String chapterName(AppLocalizations l10n, List<ChapterMark> marks, int index) =>
    marks[index].$1.isEmpty
    ? l10n.book_chapter_numbered(index + 1)
    : marks[index].$1;
