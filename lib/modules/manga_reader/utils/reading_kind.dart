library;

import 'package:mangayomi/models/manga.dart';

final _stripWords = RegExp(
  'webtoon|longstrip|manhwa|manhua|웹툰|条漫|條漫|韩漫|韓漫|长条|長條|'
  'ウェブトゥーン|縦読み|タテ読み|縦スクロール|タテスクロール|'
  'вебтун|манхва|манхуа|маньхуа|เว็บตูน|มังฮวา|มันฮวา|ويبتون|مانهوا',
);
final _separators = RegExp(r'[\s_-]');

bool namesALongStrip(List<String>? genres) =>
    genres?.any(
      (genre) =>
          _stripWords.hasMatch(genre.toLowerCase().replaceAll(_separators, '')),
    ) ??
    false;

final _tallTitles = <int>{};

bool isLongStrip(Manga manga) =>
    _tallTitles.contains(manga.id) || namesALongStrip(manga.genre);

void noteLongStrips(Iterable<int> mangaIds) => _tallTitles.addAll(mangaIds);

class TallPages {
  final _tall = <int>{};

  bool add(int number, double width, double height) {
    if (height > width * 2.3) _tall.add(number);
    return _tall.length >= 2;
  }
}
