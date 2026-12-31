import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as riv;
import 'package:mangayomi/models/skip_times.dart';
import 'package:mangayomi/modules/player/find_subtitles/subtitle_providers.dart';
import 'package:mangayomi/modules/player/mixins/anime_track_selection_mixin.dart';
import 'package:mangayomi/providers/player_state_provider.dart';
import 'package:mangayomi/providers/show_info_provider.dart';
import 'package:mangayomi/services/aniskip.dart';
import 'package:mangayomi/services/discovery/discovery_media.dart';
import 'package:mangayomi/services/marked_times.dart';
import 'package:mangayomi/services/skip_show.dart';
import 'package:mangayomi/services/subtitles/cinemeta.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';

enum SkipLookup { off, searching, done, noShow, failed }

typedef SkipReport = ({SkipLookup state, List<SkipSpan> found, String? show});

typedef SkipChoice = ({DiscoveryMedia? anime, CinemetaTitle? series});

mixin AnimeSkipMixin<T extends riv.ConsumerStatefulWidget>
    on riv.ConsumerState<T>, AnimeTrackSelectionMixin<T> {
  ValueNotifier<Duration> get skipPosition;
  ValueNotifier<Duration?> get skipTotal;

  bool endEpisode();

  void skipSeek(Duration to) => unawaited(trackPlayer.seek(to));

  bool get skipsNothing;

  SkipGuide _guide = SkipGuide();
  List<SkipSpan> _found = const [];
  int _lookup = 0;

  bool _answered = false;
  late final riv.ProviderSubscription<bool> _aniSkip;
  late final riv.ProviderSubscription<bool> _automatic;

  final ValueNotifier<SkipReport> skipReport = ValueNotifier((
    state: SkipLookup.off,
    found: const [],
    show: null,
  ));

  final ValueNotifier<SkipSpan?> skipOffer = ValueNotifier(null);

  final ValueNotifier<({SkipSpan span, Duration from})?> skipUndo =
      ValueNotifier(null);

  final ValueNotifier<List<(int, int)>> skipRanges = ValueNotifier(const []);

  void startSkips() {
    seriesPicks.addListener(_ownTimesSet);
    skipTotal.addListener(_placeSkips);
    _aniSkip = ref.listenManual(
      enableAniSkipStateProvider,
      (_, _) => lookUpSkips(),
    );
    _automatic = ref.listenManual(enableAutoSkipStateProvider, (_, _) {});
  }

  void disposeSkips() {
    _lookup++;
    _aniSkip.close();
    _automatic.close();
    seriesPicks.removeListener(_ownTimesSet);
    skipTotal.removeListener(_placeSkips);
    skipReport.dispose();
    skipOffer.dispose();
    skipUndo.dispose();
    skipRanges.dispose();
  }

  void resetSkips() {
    _lookup++;
    _guide = SkipGuide();
    _found = const [];
    _answered = false;
    skipOffer.value = null;
    skipUndo.value = null;
    skipRanges.value = const [];
  }

  Future<void> lookUpSkips() async {
    final lookup = ++_lookup;
    bool current() => mounted && lookup == _lookup;
    void report(
      SkipLookup state, {
      List<SkipSpan> found = const [],
      String? show,
    }) {
      if (!current()) return;
      _found = found;
      _answered = state != SkipLookup.searching;
      skipReport.value = (state: state, found: found, show: show);
      _placeSkips();
    }

    if (!_aniSkip.read() || skipsNothing) return report(SkipLookup.off);
    report(SkipLookup.searching);
    Timer? patience;
    try {
      final length = await _length();
      if (!current()) return;
      patience = Timer(const Duration(seconds: 8), () {
        if (!current()) return;
        _answered = true;
        _placeSkips();
      });
      final (show, times) = await skipTimesOf(
        trackEpisode,
        webInfo: ref.read(webEpisodeInfoStateProvider),
        picked: seriesPicks.show,
        found: seriesPicks.foundShow,
        series: seriesPicks.series,
        aniSkip: (malId, number) => skipTimes(malId, number, length),
        marked: () => markedTimes(length),
      );
      if (show == null) return report(SkipLookup.noShow);
      report(SkipLookup.done, found: times, show: show);
    } on StateError {
    } catch (error, stack) {
      recordError(
        error,
        stack: stack,
        source: 'skip_times',
        level: LogLevel.warning,
      );
      report(SkipLookup.failed);
    } finally {
      patience?.cancel();
    }
  }

  @protected
  Future<List<SkipSpan>> skipTimes(
    int malId,
    int episode,
    Duration length,
  ) async => fetchSkipTimes(
    malId,
    episode,
    length,
    keptIn: await skipTimesDirectory(),
  );

  @protected
  Future<(SkipSeries?, List<SkipSpan>)> markedTimes(Duration length) async =>
      MarkedTimes(
        ref.read(subtitleNetProvider),
        keptIn: await skipTimesDirectory(),
      ).of(trackEpisode, length, picked: seriesPicks.series);

  Future<Duration> _length() async {
    final known = skipTotal.value ?? Duration.zero;
    return known > Duration.zero
        ? known
        : trackPlayer.stream.duration.firstWhere((d) => d > Duration.zero);
  }

  int get openingLength =>
      seriesPicks.introLength ?? ref.read(defaultSkipIntroLengthStateProvider);

  void _placeSkips() {
    final own = seriesPicks;
    _guide.spans = episodeSkips(
      _found,
      skipTotal.value ?? Duration.zero,
      opening: _answered && own.skipOpening
          ? (
              Duration(seconds: own.openingStart),
              Duration(seconds: openingLength),
            )
          : null,
      ending: _answered && own.skipEnding
          ? Duration(seconds: own.endingLength)
          : null,
      endingTail: Duration(seconds: own.endingTail),
    );
    skipRanges.value = [
      for (final s in _guide.spans)
        (s.start.inMilliseconds, s.end.inMilliseconds),
    ];
  }

  void _ownTimesSet() {
    final before = skipRanges.value;
    _placeSkips();
    if (!listEquals(before, skipRanges.value)) {
      _guide.stayAt(skipPosition.value);
    }
  }

  Duration followSkips(Duration position) {
    final total = skipTotal.value ?? Duration.zero;
    if (total <= Duration.zero) return total;
    final automatic = _automatic.read();
    final (:skip, :offer) = _guide.follow(position, automatic: automatic);
    final over = _guide.endOf(total, automatic: automatic);
    if (skip != null) skipPart(skip, automatic: true);
    if (skipOffer.value != offer) skipOffer.value = offer;
    if (skipUndo.value case final undo?
        when position > undo.span.end + const Duration(minutes: 1)) {
      skipUndo.value = null;
    }
    return over;
  }

  void skipPart(SkipSpan span, {bool automatic = false}) {
    final from = skipPosition.value;
    _guide.leave(span);
    skipOffer.value = null;
    AppLogger.log(
      '[player] ${automatic ? 'skips' : 'skipped'} the ${span.part.name} '
      'at ${from.inSeconds} s, to ${span.end.inSeconds} s',
    );
    final total = skipTotal.value ?? Duration.zero;
    final ends = runsToEnd(span, total);
    if (ends && endEpisode()) return;
    skipSeek(ends ? total : span.end);
    if (automatic) skipUndo.value = (span: span, from: from);
  }

  void undoSkip() {
    final undo = skipUndo.value;
    skipUndo.value = null;
    if (undo != null) skipSeek(undo.from);
  }

  void keepEnding() => _guide.keep(SkipPart.ending);

  void pickSkipShow(SkipChoice picked) {
    switch (picked) {
      case (anime: final anime?, series: _):
        seriesPicks.show = (malId: anime.idMal!, title: anime.title);
      case (anime: _, series: final series?):
        seriesPicks.series = (
          imdb: series.imdb,
          title: series.label,
          film: series.film,
        );
        unawaited(lookUpSkips());
        return;
      case _:
        return;
    }
    unawaited(lookUpSkips());
    if (trackEpisode.mangaId case final id?) {
      unawaited(ref.read(showInfoProvider(id).notifier).refresh());
    }
  }
}
