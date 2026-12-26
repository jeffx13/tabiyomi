import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/modules/cast/casting.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/utils/chapter_marks.dart';

export 'package:mangayomi/utils/chapter_marks.dart';
import 'package:media_kit/media_kit.dart';

List<ChapterMark> parseChapterList(String json) {
  try {
    return [
      for (final chapter in jsonDecode(json) as List)
        (
          (chapter['title'] as String? ?? '').trim(),
          ((chapter['time'] as num) * 1000).round(),
        ),
    ];
  } catch (_) {
    return const [];
  }
}

Duration? chapterStep(
  List<ChapterMark> marks,
  Duration at, {
  required bool next,
}) {
  if (marks.isEmpty) return null;
  var index = chapterAt(marks, at);
  if (next) {
    index++;
  } else if (at.inMilliseconds - marks[index].$2 <= 3000) {
    index--;
  }
  if (index < 0 || index >= marks.length) return null;
  return Duration(milliseconds: marks[index].$2);
}

bool ranIntoNextChapter(List<ChapterMark> marks, Duration from, Duration to) =>
    to > from &&
    to - from < const Duration(seconds: 5) &&
    chapterAt(marks, to) > chapterAt(marks, from);

class ChapterSteps {
  ChapterSteps({
    required this.marks,
    required this.current,
    required this.soundOnly,
    required this.player,
    this.remote,
    this.onRanOut,
  });

  final ValueNotifier<List<ChapterMark>> marks;
  final ValueNotifier<int?> current;
  final bool Function() soundOnly;
  final Player player;

  final RemotePlayback? Function()? remote;

  final VoidCallback? onRanOut;

  Duration get _at => remote?.call()?.position ?? player.state.position;

  Duration _heard = Duration.zero;

  int _file = 0;

  late final Listenable changes = Listenable.merge([marks, current]);

  Future<void> read() async {
    final platform = player.platform;
    if (!soundOnly() || platform is! NativePlayer) return;
    if (player.state.duration <= Duration.zero) return;
    final file = _file;
    final list = await platform.getProperty('chapter-list');
    if (file != _file) return;
    final all = parseChapterList(list);
    if (all.isEmpty) current.value = null;
    marks.value = all;
    follow(player.state.position);
  }

  void follow(Duration position) {
    final all = chapters;
    final from = _heard;
    _heard = position;
    if (all.isEmpty) return;
    current.value = chapterAt(all, position);
    if (ranIntoNextChapter(all, from, position)) onRanOut?.call();
  }

  void clear() {
    _file++;
    current.value = null;
    marks.value = const [];
    _heard = Duration.zero;
  }

  void close() => _file++;

  List<ChapterMark> get chapters => soundOnly() ? marks.value : const [];

  bool get apply => chapters.isNotEmpty;

  (Duration, Duration)? spanAt(Duration at, Duration length) =>
      apply ? chapterSpan(chapters, chapterAt(chapters, at), length) : null;

  String? name(AppLocalizations l10n) {
    final all = chapters;
    final at = current.value;
    return at == null || at >= all.length ? null : chapterName(l10n, all, at);
  }

  bool has({required bool next}) =>
      apply && (!next || chapterAt(chapters, _at) < chapters.length - 1);

  bool go({required bool next}) {
    final target = chapterStep(chapters, _at, next: next);
    if (target == null) return false;
    final away = remote?.call();
    away == null ? player.seek(target) : away.seek(target);
    return true;
  }
}
