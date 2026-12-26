import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/same_chapter.dart';

void main() {
  Listing listing(
    List<String> names, {
    ItemType kind = ItemType.anime,
    List<String> genres = const [],
    String title = 'Show',
  }) => Listing(
    title,
    [for (final name in names) Chapter(mangaId: null, name: name)],
    kind: kind,
    genres: genres,
  );

  List<String?> found(
    String name,
    List<String> there, {
    List<String> beside = const [],
    ItemType kind = ItemType.anime,
    List<String> genres = const [],
  }) {
    final from = listing([name, ...beside], kind: kind, genres: genres);
    return [
      for (final row in listing(there, kind: kind).same(from.rows.first, from))
        row.name,
    ];
  }

  test('an episode is the one of its season and number elsewhere', () {
    expect(found('Episode 2', ['第1集', '第2集', '第3集']), ['第2集']);
    expect(found('S2 E1', ['S1 E1', 'S2 E1', 'S2 E2']), ['S2 E1']);
    expect(found('Episode 2', ['第2集', '第2集 修复版']), isEmpty);
    expect(found('第1卷 第5章', ['第5章'], kind: ItemType.novel), ['第5章']);
  });

  test('an issue of a variety show is the same half, kind and day', () {
    const halves = ['第2期下', '第3期上', '第3期下', '第3期加更版'];
    expect(found('第3期下', halves, beside: ['第3期上']), ['第3期下']);
    expect(found('第3期下：嘉宾来了', halves), ['第3期下']);
    expect(found('第3期下', ['第3期上']), isEmpty);
    expect(found('第3期', ['第3期加更版']), isEmpty);
    expect(found('第3期', ['第2期', '第3期']), ['第3期']);
    expect(found('0730期', ['20260723期', '20260730期']), ['20260730期']);
    expect(found('20260730 第3期上', ['第3期上', '第3期下']), ['第3期上']);
    expect(found('第3期', ['第2集', '第3集']), ['第3集']);
    expect(found('第3集', ['第3期上']), isEmpty);
  });

  test('a film is what a title has, in each language and size', () {
    expect(found('正片', ['HD中字']), ['HD中字']);
    expect(found('第1集', ['1080P']), ['1080P']);
    expect(found('正片', ['1080P', '预告片']), ['1080P']);
    expect(found('国语', ['原声', '国语'], beside: ['原声'], genres: ['电影']), ['国语']);
    expect(found('大结局', ['花絮'], beside: ['第1集', '第2集']), isEmpty);
    expect(found('番外 1', ['第1集', '番外1']), ['番外1']);
  });
}
