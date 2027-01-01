import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/book_reader/section_text.dart';
import 'package:mangayomi/modules/downloads/download_ahead.dart';
import 'package:mangayomi/modules/reader_common/novel_reader_controller_provider.dart';
import 'package:mangayomi/modules/reader_common/chapter_finished.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/sentences.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';
import 'package:mangayomi/modules/read_aloud/spoken.dart';
import 'package:mangayomi/modules/widgets/sleep_panel.dart';
import 'package:mangayomi/providers/listening_memory.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/download_manager/delete_after_reading.dart';
import 'package:mangayomi/services/now_playing.dart';
import 'package:mangayomi/services/reader/chapter_name.dart';
import 'package:mangayomi/utils/duration_text.dart';
import 'package:mangayomi/utils/headers.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/sleep_timer.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'read_aloud.g.dart';

/// iOS holds back a web page's calls while the app is off screen
bool get appIsHidden => switch (WidgetsBinding.instance.lifecycleState) {
  AppLifecycleState.paused ||
  AppLifecycleState.hidden ||
  AppLifecycleState.detached => true,
  _ => false,
};

@Riverpod(keepAlive: true)
class ReadAloud extends _$ReadAloud {
  static NovelTtsService get _tts => NovelTtsService.instance;

  OpenReader? _reader;
  VoiceLeft? _left;
  bool _leftAway = false;
  (SectionText, int, int)? _keptAt;

  final _finished = <int>{};

  final sleeper = SleepTimer();

  HeardPlace? _setAt;

  DateTime? _saidStop;

  HeardPlace? stoppedAt;
  ProviderSubscription<BookReaderOptions>? _options;
  ProviderSubscription<int>? _skip;
  ProviderSubscription<String?>? _language;
  bool _fellBack = false;
  final _listened = Stopwatch();
  final _sinceKept = Stopwatch()..start();
  @visibleForTesting
  Duration keepEvery = const Duration(seconds: 10);

  @override
  Spoken? build() {
    final tts = _tts..addListener(_follow);
    sleeper
      ..attach(
        this,
        plays: () => _tts.state == TtsState.playing,
        asleep: _fellAsleep,
      )
      ..addListener(_sayStop);
    final lifecycle = AppLifecycleListener(onStateChange: (_) => _count());
    final events = [
      tts.paragraphIndexStream.listen((_) => _moved()),
      tts.wordProgressStream.listen((_) => _moved()),
      tts.errorStream.listen((message) {
        botToast(localizedMessage((l10n) => l10n.tts_error(message)));
      }),
      tts.fallbackStream.listen((message) {
        if (_fellBack) return;
        _fellBack = true;
        botToast(localizedMessage((l10n) => l10n.tts_azure_fallback(message)));
      }),
    ];
    ref.onDispose(() {
      tts.removeListener(_follow);
      lifecycle.dispose();
      sleeper
        ..removeListener(_sayStop)
        ..detach(this);
      for (final e in events) {
        unawaited(e.cancel());
      }
    });
    return null;
  }

  String _languageOf(SpokenBook book, SectionText text) =>
      !const {'', 'und', 'mul', 'all'}.contains(book.language)
      ? book.language
      : ref.read(ttsLanguageStateProvider) ??
            guessLanguage(text.paragraphs.take(30).join('\n'));

  Future<void> start(
    SpokenBook book,
    int section,
    SectionText text, {
    required int paragraph,
    required int offset,
    required OpenReader reader,
    VoiceLeft? left,
    bool paused = false,
  }) {
    keepPlace();
    final was = state;
    if (was != null) _record(was.row);
    if (sleeper.value != null && was?.within(book) == null) sleeper.set(null);
    _reader = reader;
    _left = left;
    _finished.clear();
    _fellBack = false;
    _options ??= ref.listen(
      bookReaderOptionsProvider,
      fireImmediately: true,
      (_, o) => _tts
        ..setVoices(o.voices, o.dialogueVoices)
        ..setRules(o.speechRules),
    );
    _skip ??= ref.listen(
      defaultDoubleTapToSkipLengthStateProvider,
      fireImmediately: true,
      (_, seconds) => _tts.setSkipAmount(Duration(seconds: seconds)),
    );
    _language ??= ref.listen(ttsLanguageStateProvider, (_, _) {
      final now = state;
      if (now == null) return;
      final language = _languageOf(now.book, now.text);
      if (language == now.language) return;
      state = Spoken(
        now.book,
        now.section,
        now.text,
        language: language,
        open: now.open,
      );
      _tts.setLanguage(language);
    });
    final language = _languageOf(book, text);
    final next = Spoken(book, section, text, language: language, open: true);
    _enter(next, at: (paragraph, offset));
    _tts
      ..onEnd = _readOn
      ..setLanguage(language)
      ..setSpeed(ref.read(ttsSpeechRateStateProvider))
      ..setPitch(ref.read(ttsPitchStateProvider));
    final started = _tts.start(
      next.part(
        paragraph: paragraph,
        offset: wordStartAt(text.paragraphs[paragraph], offset),
      ),
      paused: paused,
    );
    _remember();
    return started;
  }

  Chapter? get row => state?.row;

  HeardPlace? get _heard {
    final now = state;
    final place = this.place;
    final id = now?.row.id;
    return now == null || now.book.incognito || place == null || id == null
        ? null
        : (chapterId: id, place: place);
  }

  ListeningMemoryNotifier get _memory =>
      ref.read(listeningMemoryProvider.notifier);

  void _remember() {
    if (_heard case final at?) _memory.keepLast(at);
  }

  bool attach(SpokenBook book, OpenReader reader, {VoiceLeft? left}) {
    final here = state?.within(book);
    if (here == null) return false;
    state = here.copyWith(open: true);
    _reader = reader;
    _left = left;
    _count();
    return true;
  }

  void detach(OpenReader reader) {
    if (_reader != reader) return;
    _leftAway = reader.away();
    _reader = null;
    _left = null;
    _count();
    // A disposing widget can't make others rebuild
    scheduleMicrotask(() {
      if (ref.mounted && _reader == null) {
        state = state?.copyWith(open: false);
      }
    });
  }

  void setSleep(Sleep? sleep) {
    sleeper.set(sleep);
    if (sleep == null) return;
    _followSleep();
    _setAt = _heard;
    _memory.keepSlept(null);
  }

  List<SleepStop> sleepStops() {
    final now = state;
    if (now == null) return const [];
    final Spoken(:book, :section) = now;
    var there = 1;
    for (
      var next = book.chapterAfter(section);
      next != null && there < sleepCounts.last;
      next = book.chapterAfter(next)
    ) {
      there++;
    }
    return [
      for (final count in sleepCounts)
        if (count <= there)
          () {
            final (length, left) = _chaptersLast(now, count);
            return (
              end: SleepEnd.chapter,
              chapters: count,
              name: there > 1
                  ? null
                  : localizedMessage((l10n) => l10n.sleep_this_chapter),
              length: length,
              left: left,
            );
          }(),
    ];
  }

  String? sleepStopsAfter() {
    final now = state;
    final sleep = sleeper.value;
    if (now == null || sleep?.end == null || now.book.unnamed) return null;
    var at = now.section;
    for (var more = sleep!.toGo - 1; more > 0; more--) {
      at = now.book.chapterAfter(at) ?? at;
    }
    return now.book.rows[at].name;
  }

  (Duration, Duration) _chaptersLast(
    Spoken now,
    int chapters, [
    (int, int)? at,
  ]) {
    final (paragraph, offset) = at ?? (_tts.currentIndex, _tts.position);
    final (all, left) = now.toSay(paragraph, offset, chapters: chapters);
    Duration lasts(double length) =>
        Duration(seconds: (length / _tts.pace).ceil());
    return (lasts(all), lasts(left));
  }

  void _followSleep([int passed = 0, (int, int)? at]) {
    final now = state;
    final sleep = sleeper.value;
    if (now == null || sleep?.end == null) return;
    final toGo = sleep!.toGoAfter(passed);
    final (length, left) = _chaptersLast(now, toGo, at);
    sleeper.follow(toGo: toGo, length: length, left: left);
  }

  void _fellAsleep() {
    unawaited(_tts.pause());
    _memory.keepSlept(_setAt);
  }

  void _sayStop() {
    final now = state;
    if (now != null && _stopsAt != _saidStop) _describe(now);
  }

  DateTime? get _stopsAt =>
      _tts.state == TtsState.playing ? sleeper.stopsAt : null;

  void _enter(Spoken next, {(int, int)? at}) {
    final was = state;
    state = next;
    _followSleep(
      was?.book.manga.id == next.book.manga.id
          ? next.book.chaptersBetween(was!.section, next.section)
          : 0,
      at,
    );
    if (next.row.id != was?.row.id) {
      if (!_watched) _record(next.row, always: true);
      unawaited(downloadAheadIn(ref.container, next.row));
    }
    _describe(next);
    unawaited(_readyNext(next));
  }

  Future<void> _readyNext(Spoken now) async {
    final Spoken(:book, :section, :language) = now;
    final next = book.after(section);
    try {
      final found = next == null
          ? null
          : await firstReadable(next, book.after, book.textOf);
      if (!identical(state?.text, now.text)) return;
      _tts.ahead = found == null
          ? null
          : Spoken(book, found.$1, found.$2, language: language).part();
      if (book.web && !book.incognito) {
        for (final i in [section, ?found?.$1]) {
          await ChapterCache().keepText(book.rows[i], (await book.textOf(i))!);
        }
      }
    } catch (_) {}
  }

  void _follow() {
    final now = state;
    if (_tts.part?.id case final Spoken part) {
      if (!identical(part.text, now?.text)) {
        _enter(part.copyWith(open: now?.open));
        _remember();
      }
    } else if (now != null) {
      stoppedAt = _heard;
      keepPlace();
      _memory.forget(now.row.id!);
      if (_left case final left? when appIsHidden) {
        if (place case final place?) left(now.row, place);
      }
      _record(now.row);
      sleeper.set(null);
      _options?.close();
      _options = null;
      _skip?.close();
      _skip = null;
      state = null;
      if (_reader == null) unawaited(PendingDownloadDeletions.flush());
    }
    _count();
    if (_tts.state == TtsState.paused) keepPlace();
    if (_tts.state == TtsState.playing) _sleepAgain();
    _sayStop();
  }

  void _sleepAgain() {
    final sleep = sleeper.again();
    if (sleep == null) return;
    setSleep(sleep);
    botToast(
      localizedMessage(
        (l10n) => l10n.sleep_timer_again(
          sleep.end == null
              ? listeningTime(l10n, sleep.length!)
              : l10n.n_chapters(sleep.chapters),
        ),
      ),
    );
  }

  Future<SpeechPart?> _readOn(bool skipped) async {
    final now = state;
    if (now == null) return null;
    final Spoken(:book, row: chapter) = now;
    final waits = !skipped && sleeper.value?.end != null;
    final stops = !skipped && !waits && !ref.read(ttsReadOnStateProvider);
    int? inChapter(int section) => switch (book.after(section)) {
      final next? when book.rows[next].id == chapter.id => next,
      _ => null,
    };
    SpeechPart part(int section, SectionText text) {
      final next = Spoken(book, section, text, language: now.language);
      return (next.within(state?.book ?? book) ?? next).part();
    }

    SpeechPart onTo(int section, SectionText text) {
      final next = part(section, text);
      if (waits &&
          book.chaptersBetween(now.section, section) >=
              (sleeper.value?.toGo ?? 1)) {
        sleeper.fallAsleep();
      }
      return next;
    }

    var end = now.section;
    if (inChapter(end) case final next?) {
      if (await firstReadable(next, inChapter, book.textOf)
          case (final at, final text)?) {
        return stops && book.unnamed ? null : onTo(at, text);
      }
    }
    for (int? i = end; i != null; i = inChapter(i)) {
      end = i;
    }
    if (!identical(state?.text, now.text)) return null;
    _finish(book, chapter);
    final next = book.after(end);
    if (stops) return null;
    if (next == null) {
      if (book.lockedAfter(end) case final locked?) {
        String said(String Function(({String title, String detail})) part) =>
            localizedMessage(
              (l10n) => part(lockedNextInWords(l10n, book.manga, locked)),
            );
        botToast(said((it) => it.title), detail: said((it) => it.detail));
      }
      return null;
    }
    final found = await firstReadable(next, book.after, book.textOf);
    if (!identical(state?.text, now.text)) return null;
    final at = found?.$1;
    final ahead = at == null ? null : book.rows[at].id;
    for (int? i = next; i != null && i != at; i = book.after(i)) {
      if (book.rows[i].id != ahead) _finish(book, book.rows[i]);
    }
    if (found == null) return null;
    return onTo(found.$1, found.$2);
  }

  void _finish(SpokenBook book, Chapter row) {
    if (row.id case final id?) _finished.add(id);
    if (_reader case final reader?) return reader.finish(row);
    if (!book.incognito) finishChapter(ref, row, web: book.web);
  }

  bool get _watched => _reader != null && !appIsHidden;

  void _moved() {
    _followSleep();
    if (_sinceKept.elapsed > keepEvery) keepPlace();
  }

  void keepPlace() {
    final now = state;
    final place = this.place;
    if (now == null || place == null) return;
    _remember();
    _sinceKept.reset();
    final at = (now.text, _tts.currentIndex, _tts.position);
    final silent = at == _keptAt;
    _keptAt = at;
    // Keep the later place if the user read past the paused voice
    if (silent && (_reader?.away() ?? _leftAway)) return;
    if (_watched && _reader!.shown()?.id == now.row.id) return;
    if (now.book.incognito || _finished.contains(now.row.id)) return;
    final own = now.book.web || now.book.sectionIds[now.section] == now.row.url;
    final later = own
        ? null
        : fractionInLaterFile(
            now.row,
            section: now.section,
            at: place['f'] as double,
            rows: now.book.rows,
            sectionIds: now.book.sectionIds,
            starts: now.book.starts,
          );
    writeChapter(now.row, (c) {
      c.position = jsonEncode(place);
      if (own) keepFraction(c, place['at'] as double);
      if (later != null && c.isRead == true) keepFraction(c, later);
    });
  }

  Map<String, dynamic>? get place =>
      state?.placeAt(_tts.currentIndex, _tts.position);

  void _count() {
    if (_tts.state == TtsState.playing && !_watched) {
      _listened.start();
    } else if (_listened.isRunning) {
      _listened.stop();
      if (state case final now?) _record(now.row);
    }
  }

  void _record(Chapter row, {bool always = false}) {
    final seconds = _listened.elapsed.inSeconds;
    if (seconds == 0 && !always) return;
    _listened.reset();
    if (state?.book.incognito ?? false) return;
    unawaited(
      ref
          .read(novelReaderControllerProvider(chapter: row).notifier)
          .setHistoryUpdate(elapsedSeconds: seconds, of: row),
    );
  }

  void _describe(Spoken now) {
    final manga = now.book.manga;
    _saidStop = _stopsAt;
    _tts.lockScreen.describe(
      title: now.row.name ?? '',
      artist: withStop(manga.name, _saidStop),
      artworkKey: 'title-${manga.id}',
      artwork: () => NowPlaying.coverOf(
        manga,
        headers: !now.book.web
            ? null
            : ref.read(
                headersProvider(
                  source: manga.source!,
                  lang: manga.lang!,
                  sourceId: manga.sourceId,
                ),
              ),
      ),
    );
  }
}
