enum SkipPart { opening, ending, recap }

typedef SkipShow = ({int malId, String title});

typedef SkipSeries = ({String imdb, String title, bool film});

typedef SkipSpan = ({SkipPart part, Duration start, Duration end, bool mixed});

List<SkipSpan> readSkipTimes(Object? answer, Duration length) {
  if (answer case {'found': false}) return const [];
  if (answer is! Map || answer['results'] is! List) {
    throw FormatException('Not a list of skip times', '$answer');
  }
  final spans = <SkipPart, SkipSpan>{};
  for (final (type, part, mixed) in const [
    ('op', SkipPart.opening, false),
    ('ed', SkipPart.ending, false),
    ('recap', SkipPart.recap, false),
    ('mixed-op', SkipPart.opening, true),
    ('mixed-ed', SkipPart.ending, true),
  ]) {
    for (final result in answer['results'] as List) {
      if (result
          case {
            'skipType': final String its,
            'interval': {'startTime': final num from, 'endTime': final num to},
          }
          when its == type) {
        final start = Duration(milliseconds: (from * 1000).round());
        var end = Duration(milliseconds: (to * 1000).round());
        if (end > length) end = length;
        if (start >= end) continue;
        spans[part] ??= (part: part, start: start, end: end, mixed: mixed);
      }
    }
  }
  return [...spans.values];
}

List<SkipSpan> readMarkedTimes(
  Object? agreed,
  Object? marked,
  Duration length, {
  Duration? film,
}) {
  final known = film != null && length - film > const Duration(minutes: 2)
      ? film
      : length;
  final spans = <SkipPart, SkipSpan>{};
  void add(SkipPart part, Object? from, Object? to) {
    Duration? at(Object? ms) =>
        ms is num ? Duration(milliseconds: ms.round()) : null;
    final start = at(from) ?? Duration.zero;
    var end = at(to) ?? known;
    if (end > known) end = known;
    final fits = part == SkipPart.ending
        ? start * 2 >= known
        : end * 2 <= known;
    if (!fits || end - start < const Duration(seconds: 5)) return;
    final later = part == SkipPart.ending ? length - known : Duration.zero;
    spans[part] ??= (
      part: part,
      start: start + later,
      end: end + later,
      mixed: false,
    );
  }

  if (agreed is Map) {
    for (final (name, part) in const [
      ('intro', SkipPart.opening),
      ('credits', SkipPart.ending),
      ('recap', SkipPart.recap),
    ]) {
      for (final said in agreed[name] as List? ?? const []) {
        if (said is Map) add(part, said['start_ms'], said['end_ms']);
      }
    }
  }
  if (marked is Map) {
    for (final (name, part) in const [
      ('intro', SkipPart.opening),
      ('outro', SkipPart.ending),
      ('recap', SkipPart.recap),
    ]) {
      if (marked[name] case final Map said) {
        add(part, said['start_ms'], said['end_ms']);
      }
    }
  }
  return [...spans.values];
}

List<SkipSpan> episodeSkips(
  List<SkipSpan> found,
  Duration length, {
  (Duration, Duration)? opening,
  Duration? ending,
  Duration endingTail = Duration.zero,
}) {
  SkipSpan? own(SkipPart part, Duration start, Duration takes) =>
      takes <= Duration.zero ||
          takes * 2 >= length ||
          start + takes > length ||
          found.any((s) => s.part == part)
      ? null
      : (part: part, start: start, end: start + takes, mixed: false);
  return [
    ...found,
    if (opening case (final start, final takes))
      ?own(SkipPart.opening, start, takes),
    if (ending != null)
      ?own(SkipPart.ending, length - ending, ending - endingTail),
  ];
}

bool runsToEnd(SkipSpan span, Duration length) =>
    span.part == SkipPart.ending &&
    length - span.end <= const Duration(seconds: 5);

class SkipGuide {
  List<SkipSpan> spans = const [];
  final _passed = <SkipPart>{};
  SkipPart? _leaving;
  SkipPart? _staying;

  SkipSpan? _at(Duration position) {
    for (final span in spans) {
      if (position >= span.start && position < span.end) return span;
    }
    return null;
  }

  ({SkipSpan? skip, SkipSpan? offer}) follow(
    Duration position, {
    required bool automatic,
  }) {
    final span = _at(position);
    if (span?.part != _leaving) _leaving = null;
    if (span?.part != _staying) _staying = null;
    if (span == null || _leaving != null) return (skip: null, offer: null);
    return automatic &&
            !span.mixed &&
            span.part != _staying &&
            !_passed.contains(span.part)
        ? (skip: span, offer: null)
        : (skip: null, offer: span);
  }

  void leave(SkipSpan span) {
    _passed.add(span.part);
    _leaving = span.part;
  }

  void keep(SkipPart part) => _passed.add(part);

  void stayAt(Duration position) => _staying = _at(position)?.part;

  Duration endOf(Duration length, {required bool automatic}) {
    if (!automatic || _passed.contains(SkipPart.ending)) return length;
    for (final span in spans) {
      if (!span.mixed && runsToEnd(span, length)) return span.start;
    }
    return length;
  }
}

(Duration, Duration) markedSpan({
  required Duration start,
  required Duration end,
  required Duration at,
  required Duration length,
  required bool isStart,
  Duration? markedStart,
  Duration? markedEnd,
}) {
  (Duration, Duration) sorted(Duration a, Duration b) =>
      a <= b ? (a, b) : (b, a);
  if (isStart) {
    if (markedEnd != null) return sorted(at, markedEnd);
    final stops = at + (end - start);
    if (end >= length || stops > length) return (at, at < end ? end : length);
    return (at, stops);
  }
  if (markedStart == null && at <= start) {
    final from = at - (end - start);
    return (from.isNegative ? Duration.zero : from, at);
  }
  return sorted(markedStart ?? start, at);
}
