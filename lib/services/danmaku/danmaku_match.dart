import 'package:mangayomi/services/danmaku/danmaku_names.dart';
import 'package:mangayomi/services/danmaku/danmaku_platform.dart';
import 'package:mangayomi/services/episode_query.dart';
import 'package:mangayomi/services/show_issue.dart';
import 'package:mangayomi/services/show_kind.dart';

typedef DanmakuPlace = ({
  DanmakuEpisode episode,
  DanmakuDoubt? doubt,
  int lacks,
});

enum _Length { very, alike, near, other, piece, unknown }

const _slack = 90, _very = 5, _telling = 600;

const _nearly = 300;

const _frameSlack = 20;

const _credits = 480;

(_Length, int) _compare(DanmakuEpisode site, int seconds) {
  if (site.seconds == 0 || seconds == 0) return (_Length.unknown, 0);
  final apart = (site.seconds - seconds).abs();
  if (apart <= _very && seconds > _telling) return (_Length.very, 0);
  if (apart <= _slack) return (_Length.alike, 0);
  final begins = site.begins, ends = site.ends;
  for (final (from, to) in [
    if (begins > 0 && ends > 0) (begins, ends),
    if (ends > 0) (0, ends),
    if (begins > 0) (begins, site.seconds),
  ]) {
    if ((to - from - seconds).abs() <= _frameSlack) {
      return (_Length.alike, from);
    }
  }
  if (site.seconds * 3 < seconds) return (_Length.piece, 0);
  return apart <= _nearly && apart * 20 <= seconds
      ? (_Length.near, 0)
      : (_Length.other, 0);
}

bool mayBeCut(DanmakuEpisode episode, int seconds) =>
    seconds > 0 &&
    episode.seconds - seconds > _slack &&
    episode.begins + episode.ends == 0;

bool sameCut(DanmakuEpisode episode, int seconds) =>
    switch (_compare(episode, seconds).$1) {
      _Length.very || _Length.alike => true,
      _ => false,
    };

int lacksOf(DanmakuEpisode episode, int seconds) =>
    _compare(episode, seconds).$2;

bool? holdsAsked(EpisodeQuery q, ShowKind? site) {
  if (site == null) return true;
  if (q.film) {
    return switch (site) {
      ShowKind.film => true,
      ShowKind.anime => q.kind == ShowKind.anime,
      ShowKind.documentary => false,
      _ => q.kind == site ? true : null,
    };
  }
  if (q.issue != null) {
    return switch (site) {
      ShowKind.variety => true,
      ShowKind.documentary => false,
      ShowKind.film => q.alone ? false : null,
      _ => null,
    };
  }
  if (site == ShowKind.film) return q.alone ? false : null;
  final two = {q.kind, site};
  return !(two.contains(ShowKind.anime) && two.contains(ShowKind.series));
}

DanmakuPlace? placeOf(
  List<DanmakuEpisode> list,
  EpisodeQuery q, {
  required DanmakuShow show,
  DanmakuDoubt? doubt,
  bool unlike = false,
  int seconds = 0,
  int offset = 0,
}) {
  if (list.isEmpty) return null;
  final issue = q.issue;
  if (q.film || q.alone && (issue?.plain ?? show.isA == ShowKind.film)) {
    return _film(list, doubt, unlike, seconds);
  }
  if (issue != null) return _issue(list, issue, show, doubt, seconds);
  final asked = q.episode;
  if (asked == null) return null;
  final byNumber = <int, DanmakuEpisode>{};
  for (final e in list) {
    if (e.number case final number?) byNumber.putIfAbsent(number, () => e);
  }
  if (byNumber.isEmpty) {
    final counted = ShowIssue(number: asked + offset);
    return _issue(list, counted, show, doubt, seconds);
  }
  final found = offset != 0
      ? byNumber[asked + offset]
      : episodeOf(byNumber, asked);
  if (found == null) return null;
  final (length, lacks) = _compare(found, seconds);
  if (length == _Length.piece) return null;
  if (doubt != null) {
    if (length == _Length.other || length == _Length.near) return null;
    final same =
        doubt == DanmakuDoubt.name &&
        length == _Length.very &&
        show.isA != ShowKind.anime;
    return (episode: found, doubt: same ? null : doubt, lacks: lacks);
  }
  final fits = switch (length) {
    _Length.other => false,
    _Length.unknown => !unlike,
    _ => true,
  };
  return (
    episode: found,
    doubt: fits ? null : DanmakuDoubt.length,
    lacks: lacks,
  );
}

DanmakuPlace? _film(
  List<DanmakuEpisode> list,
  DanmakuDoubt? doubt,
  bool unlike,
  int seconds,
) {
  if (doubt == DanmakuDoubt.season) return null;
  final found = list.reduce((a, b) {
    if (seconds == 0) return b.seconds > a.seconds ? b : a;
    return (b.seconds - seconds).abs() < (a.seconds - seconds).abs() ? b : a;
  });
  final (length, lacks) = _compare(found, seconds);
  if (length == _Length.piece) return null;
  if (doubt != null) {
    return switch (length) {
      _Length.very => (episode: found, doubt: null, lacks: lacks),
      _Length.alike => (episode: found, doubt: doubt, lacks: lacks),
      _ => null,
    };
  }
  final less = found.seconds - seconds;
  final fits = switch (length) {
    _Length.other => !unlike && less > 0 && less <= _credits,
    _Length.unknown => !unlike,
    _ => true,
  };
  return (
    episode: found,
    doubt: fits ? null : DanmakuDoubt.length,
    lacks: lacks,
  );
}

const _halves = '上中下';

DanmakuPlace? _issue(
  List<DanmakuEpisode> list,
  ShowIssue wanted,
  DanmakuShow show,
  DanmakuDoubt? doubt,
  int seconds,
) {
  final all = besideIn(show.title, wanted.kind);
  final rows = [
    for (final e in list)
      (e, ShowIssue.read(e.title, show: show.title, day: e.day)),
  ];
  rows.sort((a, b) {
    final x = a.$2.day, y = b.$2.day;
    return x == null || y == null ? 0 : x.compareTo(y);
  });
  DanmakuPlace? best;
  var most = 0, several = false, best0 = _Length.unknown;
  var byKind = false;
  int? before;
  for (final (episode, issue) in rows) {
    if (!issue.extra && issue.number != null) before = issue.number;
    final days = wanted.daysFrom(issue);
    final (length, lacks) = _compare(episode, seconds);
    if (length == _Length.piece) continue;
    final very = length == _Length.very;
    final kind = all.isEmpty ? issue.kind : all;
    final extra = kind.isNotEmpty;
    final untold =
        !wanted.extra && extra && !issue.usual && issue.number == null;
    final alike = wanted.extra
        ? extra && (kind.contains(wanted.kind) || wanted.kind.contains(kind)) ||
              !wanted.usual && bareName(episode.title).contains(wanted.kind)
        : !extra || untold && days == 0;
    if (!alike && !very) continue;
    var score = alike ? 0 : -2;
    if (days != null) {
      score += switch (days) {
        0 => 4,
        1 => 3,
        <= 3 => 1,
        _ => -4,
      };
    }
    var counted = false;
    if (wanted.number case final number?) {
      if (issue.number != null) {
        counted = issue.number == number;
      } else if (extra) {
        counted = before == number;
      }
      if (issue.number != null || extra) {
        score += counted ? 4 : (extra ? -2 : -6);
      }
    }
    if (wanted.extra && kind == wanted.kind) score++;
    if (wanted.part.isNotEmpty &&
        issue.part.isNotEmpty &&
        _halves.contains(wanted.part[0]) == _halves.contains(issue.part[0])) {
      if (wanted.part != issue.part && !very) continue;
      score += wanted.part == issue.part ? 2 : -6;
    }
    score += switch (length) {
      _Length.very => 5,
      _Length.alike => 2,
      _Length.near => 1,
      _Length.other => -3,
      _ => 0,
    };
    if (doubt != null && days != null && days > 3 && !very) continue;
    if (score < most) continue;
    if (score == most) {
      if (best == null) continue;
      several = true;
      if (episode.seconds <= best.episode.seconds) continue;
    } else {
      several = false;
    }
    most = score;
    best0 = length;
    final near = days != null && days <= 1;
    final told = switch (doubt) {
      null => counted || near,
      DanmakuDoubt.season => near,
      _ => near && (very || length == _Length.alike),
    };
    byKind =
        !told &&
        doubt == null &&
        wanted.extra &&
        kind == wanted.kind &&
        length == _Length.alike &&
        (wanted.number == null || (issue.number ?? before) == null);
    final surely =
        alike && (told || byKind) ||
        very && doubt != DanmakuDoubt.name && (days == null || days <= 3);
    best = (
      episode: episode,
      doubt: surely ? null : doubt ?? DanmakuDoubt.issue,
      lacks: lacks,
    );
  }
  if (best == null) return null;
  if (byKind && several) {
    return (
      episode: best.episode,
      doubt: DanmakuDoubt.issue,
      lacks: best.lacks,
    );
  }
  if (best.doubt != null) {
    return best0 == _Length.other ? null : best;
  }
  final fits = switch (best0) {
    _Length.other => false,
    _Length.unknown => !several,
    _ => true,
  };
  return fits
      ? best
      : (episode: best.episode, doubt: DanmakuDoubt.length, lacks: best.lacks);
}
