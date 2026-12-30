library;

import 'dart:math' as math;

import 'package:mangayomi/modules/book_reader/book_place.dart';
import 'package:mangayomi/modules/lookup/ask_conversation.dart';
import 'package:mangayomi/modules/lookup/ask_services.dart';
import 'package:mangayomi/modules/read_aloud/sentences.dart';

typedef StorySection = ({int section, String text, int length});

typedef StoryPart = ({String? chapter, String text});

typedef StoryChapter = ({double f, String name});

typedef StorySummary = ({int section, int offset, String text});

bool isPast(StorySummary summary, int section, int offset) =>
    summary.section > section ||
    summary.section == section && summary.offset > offset;

List<StoryChapter> storyChapters(List<BookTick> ticks) => [
  for (final (i, t) in ticks.indexed)
    if (i + 1 >= ticks.length || ticks[i + 1].depth <= t.depth)
      (f: t.f, name: t.label),
];

List<StoryPart> storyParts(
  List<StorySection> sections,
  List<double> starts,
  List<StoryChapter> chapters,
) {
  final parts = <StoryPart>[];
  for (final s in sections) {
    final from = s.section < starts.length ? starts[s.section] : null;
    if (from == null || chapters.isEmpty || s.length == 0) {
      if (s.text.isNotEmpty) parts.add((chapter: null, text: s.text));
      continue;
    }
    final to = s.section + 1 < starts.length ? starts[s.section + 1] : 1.0;
    var chapter = chapters.lastIndexWhere((c) => c.f <= from + 1e-9) + 1;
    var at = 0;
    void cut(int end) {
      if (end <= at) return;
      final name = chapter == 0 ? '' : chapters[chapter - 1].name;
      parts.add((
        chapter: name.isEmpty ? null : name,
        text: s.text.substring(at, end),
      ));
      at = end;
    }

    for (var i = chapter; i < chapters.length && chapters[i].f < to; i++) {
      final offset = ((chapters[i].f - from) / (to - from) * s.length).round();
      if (offset >= s.text.length) break;
      cut(offset);
      chapter = i + 1;
    }
    cut(s.text.length);
  }
  return parts;
}

List<StoryPart> partsSince(
  List<StorySection> sections,
  StorySummary before,
  List<double> starts,
  List<StoryChapter> chapters,
) {
  var told = before.offset;
  final own = <StoryPart>[];
  for (final part in storyParts(
    [...sections.where((s) => s.section == before.section)],
    starts,
    chapters,
  )) {
    if (part.text.length > told) {
      own.add((chapter: part.chapter, text: part.text.substring(told)));
    }
    told = math.max(0, told - part.text.length);
  }
  return [
    ...own,
    ...storyParts(
      [...sections.where((s) => s.section > before.section)],
      starts,
      chapters,
    ),
  ];
}

final _latin = RegExp(r'^[\x00-\u024f\u2018\u2019]+$');

List<StoryPart> passagesOf(List<StoryPart> parts, String name) {
  final find = _latin.hasMatch(name)
      ? RegExp(
          '(?<![\\p{L}\\p{N}])${RegExp.escape(name)}(?![\\p{L}\\p{N}])',
          unicode: true,
          caseSensitive: false,
        )
      : RegExp(RegExp.escape(name));
  final found = <StoryPart>[];
  for (final part in parts) {
    final text = part.text;
    final hits = find.allMatches(text).toList();
    if (hits.isEmpty) continue;
    final starts = sentenceStarts(text);
    var from = 0, to = 0;
    void keep() {
      if (to > from) {
        found.add((chapter: part.chapter, text: text.substring(from, to)));
      }
    }

    for (final hit in hits) {
      final at = sentenceAt(starts, hit.start);
      final begin = math.max(starts[math.max(0, at - 1)], hit.start - 200);
      final end = math.min(
        at + 2 < starts.length ? starts[at + 2] : text.length,
        hit.end + 300,
      );
      if (begin > to) {
        keep();
        from = begin;
      }
      to = math.max(to, end);
    }
    keep();
  }
  return found;
}

List<StoryPart> pickPassages(List<StoryPart> passages, int room) {
  final n = passages.length;
  final order = <int>{0, 1, n - 1, n - 2, n - 3, n - 4, 2};
  for (var step = n ~/ 2; step > 0; step ~/= 2) {
    for (var i = step; i < n; i += step) {
      order.add(i);
    }
  }
  final picked = <int>[];
  var left = room;
  for (final i in order) {
    if (i < 0 || i >= n) continue;
    final cost = tokensFor(passages[i].text);
    if (cost > left) continue;
    left -= cost;
    picked.add(i);
  }
  return [for (final i in picked..sort()) passages[i]];
}

List<StoryPart> soFar(List<StoryPart> parts, int room) {
  final total = parts.fold(0, (sum, p) => sum + tokensFor(p.text));
  if (total <= room) return parts;
  final tail = <StoryPart>[];
  var left = room ~/ 2;
  var rest = parts.length;
  while (rest > 0 && left > 0) {
    final part = parts[rest - 1];
    final cost = tokensFor(part.text);
    if (cost <= left) {
      tail.insert(0, part);
      left -= cost;
      rest--;
      continue;
    }
    final keep = (part.text.length * left / cost).floor();
    tail.insert(0, (
      chapter: part.chapter,
      text: part.text.substring(part.text.length - keep),
    ));
    break;
  }
  final earlier = parts.sublist(0, rest);
  if (earlier.isEmpty) return tail;
  final count = math.min(earlier.length, math.max(1, room ~/ 2 ~/ 80));
  final share = room ~/ 2 ~/ count;
  return [
    for (var k = 0; k < count; k++)
      () {
        final part = earlier[k * earlier.length ~/ count];
        final cost = tokensFor(part.text);
        return (
          chapter: part.chapter,
          text: cost <= share
              ? part.text
              : '${part.text.substring(0, part.text.length * share ~/ cost)}…',
        );
      }(),
    ...tail,
  ];
}

String _written(List<StoryPart> parts) => [
  for (final p in parts)
    p.chapter == null ? p.text : '[${p.chapter}] ${p.text}',
].join('\n\n');

class StorySubject extends AskSubject {
  const StorySubject({
    super.selection = '',
    super.title,
    super.author,
    required this.heading,
    required this.parts,
    this.before = '',
  });

  final String heading;
  final List<StoryPart> parts;

  final String before;

  @override
  String get context => [
    if (title.isNotEmpty)
      'The book: $title${author.isEmpty ? '' : ' by $author'}',
    if (before.isNotEmpty) 'The story until then, summarized:\n$before',
    '$heading\n\n${_written(parts)}',
  ].join('\n\n');

  @override
  String instructions(String language, bool long) =>
      'You help someone reading a book. Answer in $language, '
      '${long ? 'plainly, in up to three short paragraphs' : 'briefly and plainly'}. '
      'You may use **bold** and lists, no headings. Use nothing but the text '
      'given: nothing you know of the book from elsewhere, and nothing about '
      'what happens later. Where the text does not say, say so.';
}

String whoQuestion(String name) =>
    'Who or what is "$name"? Say who it is first, then in a new paragraph what '
    'happened the last time it appears, naming the chapter.';

const storyQuestion =
    'Tell the story so far: what one has to know to read on, then in a new '
    'paragraph what happened last.';

const longerQuestion = 'Tell it again at more length, from the same text only.';
