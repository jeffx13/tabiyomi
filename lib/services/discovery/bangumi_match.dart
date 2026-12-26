library;

import 'package:collection/collection.dart';
import 'package:mangayomi/services/discovery/bangumi.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/services/releases/release_history.dart';

typedef BangumiShow = ({BangumiSubject subject, List<BangumiEpisode> episodes});

typedef BangumiDay = ({DateTime day, String name});

typedef BangumiMatch = ({
  Map<int, BangumiDay> days,
  List<int> subjects,
  bool byEp,
});

const _near = 3;

const _numeral = '([0-9]+|[一二三四五六七八九十]+)';
const _formal = '壹贰叁肆伍陆柒捌玖';

const _mark =
    '(?:第 ?$_numeral ?(?:[季期]|部(?!分))|season ?([0-9]{1,2})|'
    '(?<![0-9a-z])([0-9]{1,2})(?![0-9a-z])|([$_formal])|'
    '(年番) ?[0-9]{0,2}|(完结[季篇]|最终季)|动画版|动漫版|动态漫画?|3d(?![a-z]))';
final _leading = RegExp('^ ?(?:新)?$_mark');
final _trailing = RegExp(' ?(?:新)?$_mark\$');

final _extra = RegExp('剧场版|电影|特别|番外|小剧场|泡面|前传|院线|合集|总集|序章|预告|手游|导演');

typedef _Marks = ({Set<int> seasons, bool yearly, bool finale});

_Marks _marksOf(Iterable<Match> found) {
  final seasons = <int>{};
  var yearly = false, finale = false;
  for (final m in found) {
    if (m[1] ?? m[2] ?? m[3] case final number?) {
      seasons.add(int.tryParse(number) ?? ordinalIn(m));
    } else if (m[4] case final number?) {
      seasons.add(_formal.indexOf(number) + 1);
    }
    yearly |= m[5] != null;
    finale |= m[6] != null;
  }
  return (seasons: seasons, yearly: yearly, finale: finale);
}

({String base, _Marks marks}) _titleOf(String title) {
  var rest = normalizeTitle(withoutDub(title));
  final found = <Match>[];
  for (
    var m = _trailing.firstMatch(rest);
    m != null && m.start > 0;
    m = _trailing.firstMatch(rest)
  ) {
    found.add(m);
    rest = rest.substring(0, m.start).trim();
  }
  return (base: rest, marks: _marksOf(found));
}

String bangumiKeyword(String title) => _titleOf(title).base;

({_Marks marks, bool arc})? _after(String base, String name) {
  final text = normalizeTitle(name);
  final compact = base.replaceAll(' ', '');
  var i = 0;
  for (var j = 0; j < compact.length; j++, i++) {
    while (i < text.length && text[i] == ' ') {
      i++;
    }
    if (i >= text.length || text[i] != compact[j]) return null;
  }
  var rest = text.substring(i);
  final found = <Match>[];
  for (
    var m = _leading.firstMatch(rest);
    m != null;
    m = _leading.firstMatch(rest)
  ) {
    found.add(m);
    rest = rest.substring(m.end);
  }
  if (rest.isNotEmpty && !rest.startsWith(' ')) return null;
  return (marks: _marksOf(found), arc: rest.isNotEmpty);
}

typedef _Found = ({BangumiShow show, _Marks own, _Marks all, int rank});

_Found? _found(String base, BangumiShow show) {
  final subject = show.subject;
  final main = [subject.name, ?subject.chinese];
  final own = [for (final name in main) _after(base, name)].nonNulls.toList();
  final other = [for (final name in subject.others) _after(base, name)].nonNulls
      .toList();
  if (own.isEmpty && other.isEmpty) return null;
  _Marks union(Iterable<({_Marks marks, bool arc})> names) => (
    seasons: {for (final n in names) ...n.marks.seasons},
    yearly: names.any((n) => n.marks.yearly),
    finale: names.any((n) => n.marks.finale),
  );
  final special =
      show.episodes.length == 1 ||
      main.any(_extra.hasMatch) ||
      _extra.hasMatch(subject.platform) ||
      subject.platform == 'OVA';
  return (
    show: show,
    own: union(own),
    all: union([...own, ...other]),
    rank: special
        ? 2
        : own.isNotEmpty && own.every((n) => n.arc)
        ? 1
        : 0,
  );
}

List<_Found> _family(String title, Iterable<BangumiShow> shows) {
  final base = _titleOf(title).base;
  if (base.isEmpty) return const [];
  var family = [for (final show in shows) ?_found(base, show)];
  if (family.any((f) => f.show.subject.type == bangumiAnime)) {
    family.removeWhere((f) => f.show.subject.type != bangumiAnime);
  }
  if (!title.contains('动态漫')) {
    family.removeWhere((f) => f.show.subject.platform.startsWith('动态漫'));
  }
  return family..sort(
    (a, b) => a.rank != b.rank
        ? a.rank - b.rank
        : a.show.subject.id - b.show.subject.id,
  );
}

List<BangumiSubject> subjectsOfShow(
  String title,
  Iterable<BangumiSubject> subjects,
) => [
  for (final found in _family(title, [
    for (final subject in subjects) (subject: subject, episodes: const []),
  ]))
    found.show.subject,
];

typedef _Entry = ({BangumiEpisode episode, int subject});

typedef _Count = ({Map<int, _Entry> episodes, bool byEp});

_Count _count(List<_Found> family, Map<int, DateTime> known, bool byEp) {
  final episodes = <int, _Entry>{};
  for (final (:show, own: _, all: _, rank: _) in family) {
    int numberOf(BangumiEpisode e) => byEp ? e.ep : e.sort;
    final taken = show.episodes
        .where((e) => episodes.containsKey(numberOf(e)))
        .length;
    if (taken * 2 > show.episodes.length ||
        taken > 0 && show.episodes.any((e) => numberOf(e) == 1)) {
      continue;
    }
    for (final episode in show.episodes) {
      final number = numberOf(episode);
      final had = episodes[number];
      if (had == null ||
          _fits(episode, known[number]) && !_fits(had.episode, known[number])) {
        episodes[number] = (episode: episode, subject: show.subject.id);
      }
    }
  }
  return (episodes: episodes, byEp: byEp);
}

bool _fits(BangumiEpisode episode, DateTime? known) =>
    known != null &&
    episode.day != null &&
    (dayNumber(known) - dayNumber(episode.day!)).abs() <= _near;

(int, int) _agreement(_Count count, Map<int, DateTime> known) {
  var agree = 0, differ = 0;
  for (final MapEntry(key: number, value: day) in known.entries) {
    final episode = count.episodes[number]?.episode;
    if (episode?.day == null) continue;
    _fits(episode!, day) ? agree++ : differ++;
  }
  return (agree, differ);
}

bool _holds(
  _Count count,
  List<int> numbers,
  Map<int, DateTime> known,
  DateTime today,
) {
  final newest = numbers.reversed.take(5).toList();
  final held = [for (final n in newest) ?count.episodes[n]];
  if (held.length * 2 <= newest.length) return false;
  final ahead = held.where(
    (e) =>
        e.episode.day != null &&
        dayNumber(e.episode.day!) > dayNumber(today) + 2,
  );
  if (ahead.length > 2) return false;
  final (agree, differ) = _agreement(count, known);
  return agree + differ < 3 || differ <= agree;
}

_Count? _best(
  Iterable<_Count> counts,
  List<int> numbers,
  Map<int, DateTime> known,
  DateTime today,
) {
  int score(_Count count) {
    final (agree, differ) = _agreement(count, known);
    return (agree - differ) * 100000 +
        numbers.where(count.episodes.containsKey).length;
  }

  _Count? best;
  for (final count in counts) {
    if (!_holds(count, numbers, known, today)) continue;
    if (best == null || score(count) > score(best)) best = count;
  }
  return best;
}

BangumiMatch? matchBangumi(
  String title,
  Iterable<int> numbers,
  Map<int, DateTime> known,
  Iterable<BangumiShow> shows, {
  required DateTime today,
}) {
  final here = numbers.toSet().sorted((a, b) => a - b);
  final family = _family(title, shows);
  if (here.isEmpty || family.isEmpty) return null;

  final marks = _titleOf(title).marks;
  final season = marks.seasons.firstOrNull;
  List<_Found> claiming(bool Function(_Marks) says) {
    final own = family.where((f) => says(f.own)).toList();
    return own.isNotEmpty ? own : family.where((f) => says(f.all)).toList();
  }

  final marked = switch (marks) {
    _ when season != null && season > 1 => claiming(
      (m) => m.seasons.contains(season),
    ),
    (finale: true, seasons: _, yearly: _) => claiming((m) => m.finale),
    (yearly: true, seasons: _, finale: _) => claiming((m) => m.yearly),
    _ => null,
  };

  final whole = _count(family, known, false);
  _Count? chosen;
  if (marked == null) {
    final alone = [
      for (final found in family) _count([found], known, true),
    ].where((count) => _agreement(count, known).$1 >= 2);
    chosen = _best([whole, ...alone], here, known, today);
  } else {
    chosen = _best(
      [
        if (marked.isNotEmpty) _count(marked, known, false),
        if (marked.length == 1) _count(marked, known, true),
      ],
      here,
      known,
      today,
    );
    final beyond =
        marked.isNotEmpty &&
        marked.every(
          (f) => f.show.episodes.every(
            (e) => e.sort < here.last && e.ep < here.last,
          ),
        );
    if (chosen == null &&
        (beyond ||
            season == null && marked.isEmpty ||
            _agreement(whole, known).$1 >= 2)) {
      chosen = _best([whole], here, known, today);
    }
  }
  if (chosen == null) return null;
  return (
    days: {
      for (final MapEntry(:key, value: (:episode, subject: _))
          in chosen.episodes.entries)
        if (episode.day case final day?) key: (day: day, name: episode.name),
    },
    subjects: {for (final number in here) ?chosen.episodes[number]?.subject}
        .toList(),
    byEp: chosen.byEp,
  );
}
