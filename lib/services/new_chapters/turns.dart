import 'dart:math';

import 'package:mangayomi/models/manga.dart';

const shortestWait = Duration(hours: 3);
const _longestWait = Duration(days: 3);
const _seldom = Duration(days: 14);

int dueAt(
  Manga manga, {
  required int looked,
  required bool opened,
  required bool Function() ended,
  required DateTime? Function() expected,
}) {
  final comesOut =
      opened &&
      switch (manga.status) {
        Status.publishingFinished ||
        Status.canceled ||
        Status.onHiatus => false,
        _ => !ended(),
      };
  if (!comesOut) return looked + _seldom.inMilliseconds;
  final latest = looked + _longestWait.inMilliseconds;
  return (expected()?.millisecondsSinceEpoch ?? latest).clamp(
    looked + shortestWait.inMilliseconds,
    latest,
  );
}

bool dueOnOpen(
  Manga manga, {
  required int asked,
  required int now,
  required bool locked,
  required bool Function() ended,
}) {
  if (!locked && manga.getsNothingMore) return false;
  final wait = switch (manga.status) {
    _ when locked => const Duration(minutes: 1),
    Status.ongoing ||
    Status.unknown ||
    Status.completed when !ended() => const Duration(hours: 1),
    _ => _seldom,
  };
  return now - max(asked, manga.lastUpdate ?? 0) >= wait.inMilliseconds;
}

List<Manga> dueTitles(Map<Manga, int> due, int now) {
  final ready = [
    for (final MapEntry(key: manga, value: at) in due.entries)
      if (at <= now) (manga, at),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final (manga, _) in ready) manga];
}
