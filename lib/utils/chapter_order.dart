import 'package:collection/collection.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

enum ChapterSortBy { group, order, date, name }

List<ChapterSortBy> chapterSortsFor(
  String mangaTitle,
  Iterable<Chapter> chapters,
) => [
  for (final by in const [
    ChapterSortBy.order,
    ChapterSortBy.date,
    ChapterSortBy.name,
    ChapterSortBy.group,
  ])
    if (chapterSortApplies(by, mangaTitle, chapters)) by,
];

bool chapterSortApplies(
  ChapterSortBy by,
  String mangaTitle,
  Iterable<Chapter> chapters,
) => switch (by) {
  ChapterSortBy.order => true,
  ChapterSortBy.date =>
    chapters
            .map((c) => int.tryParse(c.dateUpload ?? '') ?? 0)
            .where((date) => date > 0)
            .toSet()
            .length >
        1,
  ChapterSortBy.name => _namesSayMore(mangaTitle, chapters),
  ChapterSortBy.group =>
    chapters.map((c) => c.scanlator ?? '').toSet().length > 1,
};

final _number = RegExp(
  r'第\s*[〇零一二三四五六七八九十百千万萬两兩0-9０-９.]+\s*[章话話节節回集卷巻部季期]?'
  r'|[0-9０-９]+\s*[章话話节節回集卷巻部季期화장권부]?',
);
final _numberWord = RegExp(
  r'\b(?:chapter|chap|ch|cap[ií]tulo|capitolo|cap|kapitel|episode|episodio|'
  r'ep|folge|volume|vol|season|staffel|saison|temporada|part|no|s|e|v)\b',
);

bool _namesSayMore(String mangaTitle, Iterable<Chapter> chapters) {
  final title = mangaTitle.toLowerCase();
  final names = <String>{}, said = <String>{};
  for (final chapter in chapters) {
    final name = (chapter.name ?? '').toLowerCase();
    names.add(name);
    final words = ChapterRecognition.plainName(
      (title.isEmpty ? name : name.replaceAll(title, ''))
          .replaceAll(_number, ' ')
          .replaceAll(_numberWord, ' '),
    );
    if (words.isNotEmpty) said.add(words);
  }
  return said.length > 1 && said.length * 2 > names.length;
}

class ChapterOrder {
  ChapterOrder(String mangaTitle, Iterable<Chapter> chapters) {
    final all = chapters.toList();
    final keys = chapterKeys(mangaTitle, all);
    final story = [
      for (final c in all)
        if (c.place != null) c,
    ]..sort((a, b) => a.place!.compareTo(b.place!));

    var count = _longestCount([for (final c in story) keys[c.id]]);
    var numbered = {...count, ..._fitting(story, keys, count)};
    if (numbered.length * 2 <= story.length) count = numbered = {};

    final countKeys = [for (final i in count) keys[story[i].id]!];
    final places = <int?, (int, int, double, int)>{};
    var last = -1;
    for (final (i, c) in story.indexed) {
      if (count.contains(i)) last++;
      places[c.id] = count.contains(i)
          ? (last, 0, 0, i)
          : numbered.contains(i)
          ? _byNumber(countKeys, keys[c.id]!, i)
          : (last, 2, 0, i);
      if (numbered.contains(i)) _numbers[c.id] = keys[c.id];
    }
    for (final (i, c) in all.indexed) {
      if (c.place != null) continue;
      places[c.id] = _byNumber(countKeys, keys[c.id] ?? 0, i);
      _numbers[c.id] = keys[c.id];
    }
    this.chapters = all
      ..sort((a, b) {
        final (afterA, rankA, keyA, indexA) = places[a.id]!;
        final (afterB, rankB, keyB, indexB) = places[b.id]!;
        if (afterA != afterB) return afterA - afterB;
        if (rankA != rankB) return rankA - rankB;
        if (keyA != keyB) return keyA.compareTo(keyB);
        return indexA - indexB;
      });
  }

  static List<int> _fitting(
    List<Chapter> story,
    Map<int?, double?> keys,
    Set<int> count,
  ) {
    final groupsOf = <double, Set<String>>{};
    final whole = <int>{};
    for (final i in count) {
      final key = keys[story[i].id]!;
      (groupsOf[key] ??= {}).add(story[i].scanlator ?? '');
      whole.add(key.floor());
    }
    final fitting = <int>[];
    var run = <int>[];
    void endRun() {
      if (run.every((i) {
        final key = keys[story[i].id]!;
        final groups = groupsOf[key];
        return groups != null
            ? !groups.contains(story[i].scanlator ?? '')
            : !whole.contains(key.floor()) || run.length == 1;
      })) {
        fitting.addAll(run);
      }
      run = [];
    }

    for (final (i, c) in story.indexed) {
      if (count.contains(i)) {
        endRun();
      } else if (keys[c.id] != null) {
        run.add(i);
      }
    }
    endRun();
    return fitting;
  }

  static (int, int, double, int) _byNumber(
    List<double> countKeys,
    double key,
    int index,
  ) {
    final after = _first(countKeys.length, (i) => countKeys[i] > key) - 1;
    final copy = after >= 0 && countKeys[after] == key;
    return (after, copy ? 1 : 3, key, index);
  }

  late final List<Chapter> chapters;
  final _numbers = <int?, double?>{};

  double? numberOf(Chapter chapter) => _numbers[chapter.id];

  bool areCopies(Chapter a, Chapter b) {
    final number = numberOf(a);
    return number != null &&
        number == numberOf(b) &&
        ((a.scanlator ?? '') != (b.scanlator ?? '') ||
            _release(a) == _release(b));
  }

  List<Chapter> withoutCopies(List<Chapter> list, {Chapter? current}) {
    final kept = <double, Chapter>{};
    int rank(Chapter c) => c.id == current?.id
        ? 2
        : current != null && c.scanlator == current.scanlator
        ? 1
        : 0;
    for (final c in list) {
      final number = numberOf(c);
      if (number == null) continue;
      final previous = kept[number];
      if (previous == null || rank(c) > rank(previous)) kept[number] = c;
    }
    final names = <(double, String)>{};
    return [
      for (final c in list)
        if (switch (numberOf(c)) {
          null => true,
          final number when kept[number]!.id == c.id => true,
          final number =>
            !areCopies(kept[number]!, c) && names.add((number, _release(c))),
        })
          c,
    ];
  }

  static final _edition = RegExp(
    r'\b(?:(?:sub|dub)(?:bed)?|raws?|v[0-9]+|(?:un)?censored|uncut|'
    r'[0-9]{3,4}p|[0-9]k|f?hd)\b|国语|粤语|中配|日配|原声',
  );

  static String _release(Chapter c) => ChapterRecognition.plainName(
    (c.name ?? '').toLowerCase().replaceAll(_edition, ''),
  );

  static String editionsOf(String name) =>
      [for (final m in _edition.allMatches(name)) m[0]].join(' ');

  static Set<int> _longestCount(List<double?> keys) {
    final ends = <int>[];
    final before = List.filled(keys.length, -1);
    for (final (i, key) in keys.indexed) {
      if (key == null) continue;
      final length = _first(ends.length, (n) => keys[ends[n]]! >= key);
      if (length > 0) before[i] = ends[length - 1];
      length == ends.length ? ends.add(i) : ends[length] = i;
    }
    final rising = <int>[];
    for (var i = ends.lastOrNull ?? -1; i >= 0; i = before[i]) {
      rising.add(i);
    }
    final count = <int>{};
    double? last;
    for (final (i, key) in keys.indexed) {
      final next = rising.lastOrNull;
      if (key == null || key != last && (next == null || key != keys[next])) {
        continue;
      }
      count.add(i);
      last = key;
      if (i == next) rising.removeLast();
    }
    return count;
  }

  static int _first(int length, bool Function(int) test) {
    var low = 0, high = length;
    while (low < high) {
      final middle = (low + high) >> 1;
      test(middle) ? high = middle : low = middle + 1;
    }
    return low;
  }
}

bool seasonsStartOver(Iterable<(int, double?)> numbers) {
  final seasonsOf = <double, Set<int>>{};
  var labelled = 0, numbered = 0;
  for (final (season, number) in numbers) {
    if (number == null) continue;
    seasonsOf.putIfAbsent(number, () => {}).add(season);
    numbered++;
    if (season > 0) labelled++;
  }
  final collisions = seasonsOf.values.where((of) => of.length > 1).length;
  return collisions >= 3 || collisions >= 1 && labelled * 2 >= numbered;
}

Map<int?, double?> chapterKeys(
  String mangaTitle,
  Iterable<Chapter> chapterList,
) {
  final recognition = ChapterRecognition();
  final raw = <int?, (int, double?)>{
    for (final c in chapterList)
      c.id: recognition.seasonAndNumberOf(mangaTitle, c),
  };
  final resets = seasonsStartOver(raw.values);
  return {
    for (final entry in raw.entries)
      entry.key: switch (entry.value.$2) {
        null => null,
        final ep =>
          resets
              ? (entry.value.$1 > 0 ? entry.value.$1 * 100000 + ep : ep)
              : ep,
      },
  };
}

bool setPlaces(String mangaTitle, List<Chapter> listed) {
  final recognition = ChapterRecognition();
  var rises = 0, numbered = 0;
  double? previous;
  for (final c in listed) {
    final (_, number) = recognition.seasonAndNumberOf(mangaTitle, c);
    if (number == null) continue;
    if (previous != null) rises += number.compareTo(previous);
    previous = number;
    numbered++;
  }
  final oldestFirst = rises > 0 && numbered * 2 > listed.length;
  for (final (i, c) in listed.indexed) {
    c.place = oldestFirst ? i : listed.length - 1 - i;
  }
  return oldestFirst;
}

int _named(int season) => season == 0 ? 1 : season;

List<int> seasonsOf(String title, List<Chapter> chapters) {
  final recognition = ChapterRecognition();
  final numbers = [
    for (final chapter in chapters)
      recognition.seasonAndNumberOf(title, chapter),
  ];
  if (!seasonsStartOver(numbers)) return const [];
  return {
    for (final (season, number) in numbers)
      if (number != null) _named(season),
  }.toList()..sort();
}

({Chapter chapter, bool exact})? nearestChapter(
  String title,
  List<Chapter> chapters,
  double number, {
  int? season,
}) {
  final recognition = ChapterRecognition();
  Chapter? best;
  (int, double, double)? rank;
  for (final chapter in chapters) {
    final (s, n) = recognition.seasonAndNumberOf(title, chapter);
    if (n == null || n >= ChapterRecognition.largestChapterNumber) continue;
    if (season != null && _named(s) != season) continue;
    final aside =
        (chapter.isTrailer ?? false) ||
        ChapterRecognition.namesSpecial(title, chapter.name ?? '');
    final away = recognition
        .numbersOf(title, chapter)
        .map((own) => (own - number).abs())
        .min;
    final next = (aside ? 1 : 0, away, n);
    if (rank == null ||
        next.$1 < rank.$1 ||
        next.$1 == rank.$1 &&
            (next.$2 < rank.$2 || next.$2 == rank.$2 && next.$3 < rank.$3)) {
      (best, rank) = (chapter, next);
    }
  }
  return best == null ? null : (chapter: best, exact: rank!.$2 == 0);
}

int? seasonAmong(List<int> seasons, int? season) =>
    season != null && seasons.contains(_named(season))
    ? _named(season)
    : seasons.lastOrNull;
