import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/cast/casting.dart';
import 'package:mangayomi/modules/player/providers/auto_play_next_provider.dart';
import 'package:mangayomi/modules/player/utils/file_chapters.dart';
import 'package:mangayomi/modules/player/utils/player_sleep.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/player/widgets/book_chapters.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/modules/widgets/sleep_panel.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/book_voice/book_voice.dart';
import 'package:mangayomi/services/reader/locked_chapters.dart';
import 'package:mangayomi/utils/chapter_marks.dart';
import 'package:mangayomi/utils/duration_text.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/sleep_timer.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:media_kit/media_kit.dart';

typedef _Ahead = ({
  Chapter file,
  List<ChapterMark> marks,
  int at,
  Duration? end,
  Duration? left,
});

mixin AnimeSleepMixin<T extends riv.ConsumerStatefulWidget>
    on riv.ConsumerState<T> {
  Player get trackPlayer;
  Chapter get settingsEpisode;

  (Manga, Chapter) get countedEpisode;

  bool get atItsPlace;
  ChapterSteps get fileChapters;
  SeriesPicks get seriesPicks;
  RemotePlayback? get backgroundRemote;
  bool get controlsHasPicture;
  set pausedWhileCovered(bool covered);

  ValueNotifier<double> get settingsPlaybackSpeed;

  ({int file, Duration at})? _setAt;

  Duration? _stopsAt;

  ({int? id, List<Chapter> files, int at, List<Chapter> after})? _fileOf;

  static ({int? file, int of, int at})? _wasAt;

  Duration get _place =>
      backgroundRemote?.position ?? trackPlayer.state.position;
  Duration get _length =>
      backgroundRemote?.duration ?? trackPlayer.state.duration;
  double get _rate => backgroundRemote?.rate ?? settingsPlaybackSpeed.value;

  void startSleep() => playerSleep.attach(
    this,
    plays: () => backgroundRemote?.playing ?? trackPlayer.state.playing,
    asleep: _fellAsleep,
  );

  void stopSleep() => playerSleep.detach(this);

  void setSleep(Sleep? sleep) {
    _stopsAt = null;
    _wasAt = null;
    playerSleep.set(sleep);
    if (sleep == null) return;
    followSleep();
    final file = settingsEpisode.id;
    _setAt = file == null ? null : (file: file, at: _place);
    if (seriesPicks.slept != null) seriesPicks.slept = null;
  }

  void sleepAgain() {
    final sleep = playerSleep.again();
    if (sleep == null) return;
    setSleep(sleep);
    botToast(
      localizedMessage((l10n) => l10n.sleep_timer_again(sleepSaid(sleep))),
    );
  }

  String sleepSaid(Sleep sleep) => localizedMessage(
    (l10n) => switch (sleep.end) {
      null => listeningTime(l10n, sleep.length!),
      SleepEnd.chapter => sleepChaptersSaid(l10n, sleep.chapters),
      SleepEnd.file => _isWhole ? l10n.sleep_whole_book : l10n.n_files(1),
    },
  );

  String sleepChaptersSaid(AppLocalizations l10n, int count) =>
      controlsHasPicture ? l10n.n_episodes(count) : l10n.n_chapters(count);

  void _fellAsleep() {
    final remote = backgroundRemote;
    pausedWhileCovered = false;
    remote == null ? unawaited(trackPlayer.pause()) : remote.pause();
    botToast(localizedMessage((l10n) => l10n.sleep_timer_paused));
    final from = _setAt;
    final file = settingsEpisode.id;
    if (from == null ||
        file == null ||
        controlsHasPicture ||
        ref.read(incognitoModeStateProvider)) {
      return;
    }
    seriesPicks.slept = (
      file: from.file,
      at: from.at,
      endFile: file,
      end: _place,
    );
  }

  void followSleep() {
    final passed = _chaptersPassed();
    if (playerSleep.value case final sleep? when sleep.end != null) {
      final toGo = sleep.toGoAfter(passed);
      final (length, left) = toGo > 1
          ? (null, _leftOf(_ahead().take(toGo)))
          : _partOf(sleep.end!);
      playerSleep.follow(toGo: toGo, length: length, left: left);
    }
    final slept = seriesPicks.slept;
    if (slept == null) return;
    final file = settingsEpisode.id;
    final awake = _place - (file == slept.endFile ? slept.end : Duration.zero);
    if (awake > const Duration(minutes: 5) &&
        (file == slept.endFile || file != slept.file)) {
      seriesPicks.slept = null;
    }
  }

  (Duration?, Duration?) _partOf(SleepEnd end) {
    final length = _length;
    if (length <= Duration.zero) return (null, null);
    final (from, to) =
        switch (end) {
          SleepEnd.chapter => fileChapters.spanAt(_place, length),
          SleepEnd.file => null,
        } ??
        (Duration.zero, length);
    final left = to - _place;
    return (
      (to - from) * (1 / _rate),
      left > Duration.zero ? left * (1 / _rate) : Duration.zero,
    );
  }

  Duration? sleepMark() {
    final sleep = playerSleep.value;
    if (sleep == null) {
      final slept = seriesPicks.slept;
      return slept?.file == settingsEpisode.id ? slept!.at : null;
    }
    final length = _length;
    if (length <= Duration.zero) return null;
    if (sleep.end == SleepEnd.file) return length;
    if (sleep.end == SleepEnd.chapter) {
      final stop = _ahead().take(sleep.toGo).last;
      return identical(stop.file, settingsEpisode) ? stop.end : null;
    }
    final at = _place + sleep.left! * _rate;
    final said = _stopsAt;
    if (said == null ||
        (at - said).abs() > const Duration(seconds: 2) * _rate) {
      _stopsAt = at;
    }
    return _stopsAt! <= length ? _stopsAt : null;
  }

  SleepPlace? get sleepPlace {
    final file = settingsEpisode.id;
    if (file == null) return null;
    if (sleepMark() case final at?) return (file: file, at: at);
    if (playerSleep.value == null) {
      final slept = seriesPicks.slept;
      return slept == null ? null : (file: slept.file, at: slept.at);
    }
    if (playerSleep.goesPast) {
      final stop = _ahead().take(playerSleep.value!.toGo).last;
      return (file: stop.file.id!, at: stop.end ?? Duration.zero);
    }
    final stopsAt = _stopsAt;
    if (stopsAt == null || !ref.read(autoPlayNextFileProvider)) return null;
    var over = stopsAt - _length;
    for (final next in _whichFile().after) {
      final length = _lengthOf(next);
      if (length == Duration.zero) return null;
      if (over <= length) return (file: next.id!, at: over);
      over -= length;
    }
    return null;
  }

  Iterable<_Ahead> _ahead() sync* {
    yield* _chaptersOf(
      settingsEpisode,
      fileChapters.chapters,
      _length,
      from: _place,
    );
    for (final file in _whichFile().after) {
      final inside =
          !controlsHasPicture &&
              settingsEpisode.manga.value?.isLocalArchive == true
          ? BookVoice.instance.marks(file)
          : null;
      yield* _chaptersOf(file, inside ?? const [], _lengthOf(file));
    }
  }

  Iterable<_Ahead> _chaptersOf(
    Chapter file,
    List<ChapterMark> marks,
    Duration length, {
    Duration from = Duration.zero,
  }) sync* {
    for (
      var i = marks.isEmpty ? 0 : chapterAt(marks, from);
      i < math.max(marks.length, 1);
      i++
    ) {
      final (start, end) = marks.isEmpty
          ? (Duration.zero, length)
          : chapterSpan(marks, i, length);
      final left = end - (start > from ? start : from);
      yield (
        file: file,
        marks: marks,
        at: i,
        end: end > Duration.zero ? end : null,
        left: end <= Duration.zero
            ? null
            : left > Duration.zero
            ? left * (1 / _rate)
            : Duration.zero,
      );
    }
  }

  static Duration _lengthOf(Chapter file) =>
      Duration(milliseconds: int.tryParse(file.duration ?? '') ?? 0);

  static Duration? _leftOf(Iterable<_Ahead> chapters) {
    var all = Duration.zero;
    for (final chapter in chapters) {
      final left = chapter.left;
      if (left == null) return null;
      all += left;
    }
    return all;
  }

  int _chaptersPassed() {
    if (!atItsPlace) return 0;
    final marks = fileChapters.chapters;
    final (title, episode) = countedEpisode;
    final here = (
      file: episode.id,
      of: marks.length,
      at: marks.isEmpty ? 0 : chapterAt(marks, _place),
    );
    final was = _wasAt;
    _wasAt = here;
    if (was == null) return 0;
    if (was.file == here.file) {
      return was.of == here.of ? here.at - was.at : 0;
    }
    final files = title.chaptersInOrder();
    final from = files.indexWhere((file) => file.id == was.file);
    final to = files.indexWhere((file) => file.id == here.file);
    final rest = math.max(was.of - was.at, 1);
    if (from < 0 || to < 0) return rest;
    if (title.copiesOf([files[from]]).any((c) => c.id == here.file)) return 0;
    final between =
        {for (final c in title.getChapterListForReading(current: episode)) c.id}
            .intersection({
              for (final c in files.getRange(
                math.min(from, to) + 1,
                math.max(from, to),
              ))
                c.id,
            })
            .length;
    return to > from ? rest + between : -between - 1;
  }

  bool get _isWhole =>
      _whichFile().files.length < 2 &&
      settingsEpisode.manga.value?.isLocalArchive == true;

  List<SleepStop> sleepStops() {
    final l10n = context.l10n;
    final ahead = _ahead().take(sleepCounts.last).toList();
    final (length, left) = _partOf(SleepEnd.chapter);
    final only = ahead.length == 1;
    final file =
        !controlsHasPicture &&
        (fileChapters.apply || only && _whichFile().files.length < 2);
    return [
      if (fileChapters.apply || !file)
        for (final count in sleepCounts)
          if (count <= ahead.length)
            (
              end: SleepEnd.chapter,
              chapters: count,
              name: !only
                  ? null
                  : controlsHasPicture
                  ? l10n.sleep_this_episode
                  : l10n.sleep_this_chapter,
              length: count == 1 ? length : null,
              left: count == 1 ? left : _leftOf(ahead.take(count)),
            ),
      if (file)
        () {
          final (length, left) = _partOf(SleepEnd.file);
          return (
            end: SleepEnd.file,
            chapters: 1,
            name: _isWhole ? l10n.sleep_the_book : l10n.sleep_this_file,
            length: length,
            left: left,
          );
        }(),
    ];
  }

  String? sleepStopsAfter() {
    final sleep = playerSleep.value;
    if (sleep?.end == null) return null;
    final (:file, :marks, :at, end: _, left: _) = sleep!.end == SleepEnd.file
        ? _ahead().takeWhile((c) => identical(c.file, settingsEpisode)).last
        : _ahead().take(sleep.toGo).last;
    final l10n = context.l10n;
    if (marks.isNotEmpty) return chapterName(l10n, marks, at);
    final manga = identical(file, settingsEpisode)
        ? settingsEpisode.manga.value
        : countedEpisode.$1;
    return manga == null
        ? file.name
        : chapterDisplayName(
            file,
            manga,
            l10n,
            byNumber: ref.read(chapterNumberDisplayProvider).contains(manga.id),
          );
  }

  ({int at, int of}) get placeInBook {
    if (fileChapters.apply) {
      final marks = fileChapters.chapters;
      return (at: chapterAt(marks, _place), of: marks.length);
    }
    final (id: _, :files, :at, after: _) = _whichFile();
    return (at: at, of: at < 0 ? 0 : files.length);
  }

  ({int? id, List<Chapter> files, int at, List<Chapter> after}) _whichFile() {
    final id = settingsEpisode.id;
    if (_fileOf case final known? when known.id == id) return known;
    final (title, episode) = countedEpisode;
    bool here(Chapter file) => file.id == episode.id;
    final files = title.chaptersInOrder();
    final reading = title.getChapterListForReading(current: episode);
    return _fileOf = (
      id: id,
      files: files,
      at: files.indexWhere(here),
      after: reading
          .skipWhile((file) => !here(file))
          .skip(1)
          .takeWhile((file) => lockOf(file) == null)
          .toList(),
    );
  }
}
