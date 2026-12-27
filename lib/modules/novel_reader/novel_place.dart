import 'dart:async';
import 'dart:math' as math;

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/reader_common/novel_reader_controller_provider.dart';
import 'package:mangayomi/modules/reader_common/novel_progress.dart';
import 'package:mangayomi/modules/reader_common/reading_time.dart';
import 'package:mangayomi/modules/read_aloud/speech_html.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class NovelPlace {
  NovelPlace(
    this._readerController,
    this._chapter, {
    required this.openAt,
    this.onRest,
  }) {
    _watch.start();
    scrollController.addListener(onScroll);
  }

  final NovelReaderController _readerController;
  final Chapter _chapter;

  final double? openAt;

  /// Desktop windows close without notice, so save once scrolling stops
  final VoidCallback? onRest;
  Timer? _rest;

  final scrollController = ScrollController();

  final rebuild = StreamController<double>.broadcast();

  double offset = 0;
  double maxOffset = 0;

  bool scrolled = false;
  bool restoreScheduled = false;

  double endPageExtent = 0;

  String? _html;
  String? get html => _html;

  double? minutes;

  set html(String? value) {
    if (value == null || value == _html) return;
    _html = value;
    _length = null;
    minutes = readingMinutes(value);
  }

  final _watch = Stopwatch();
  int _countedSeconds = 0;
  double? _countedTo;
  ({int characters, int words})? _length;
  final _left = LeftPlace();
  bool _closed = false;

  double get textScrollExtent => scrollController.hasClients
      ? math.max(0, scrollController.position.maxScrollExtent - endPageExtent)
      : 0;

  double get fraction =>
      maxOffset > 0 ? (offset / maxOffset).clamp(0.0, 1.0) : 0.0;

  double get savedProgress => openAt ?? savedFraction(_chapter.lastPageRead);

  void at(double progress) {
    final whole = maxOffset > 0 ? maxOffset : 10000.0;
    offset = progress * whole;
    maxOffset = whole;
    _atOpenedEnd = _atOpenedEnd && readToEnd(offset, maxOffset);
  }

  late bool _atOpenedEnd = openAt == 1;

  void turned(double progress, {required bool scrubbing}) {
    at(progress);
    if (!scrubbing) keepOffset();
    rebuild.add(offset);
    _restSoon();
  }

  void keepOffset() {
    if (_atOpenedEnd) return;
    _readerController.setChapterOffset(offset, maxOffset, true);
  }

  void onScroll() {
    if (!scrollController.hasClients) return;
    maxOffset = textScrollExtent;
    offset = math.min(scrollController.offset, maxOffset);
    _atOpenedEnd = _atOpenedEnd && readToEnd(offset, maxOffset);
    rebuild.add(offset);
    _restSoon();
  }

  void _restSoon() {
    _rest?.cancel();
    if (onRest case final save?) {
      _rest = Timer(const Duration(seconds: 4), save);
    }
  }

  bool step(bool next) {
    if (!scrollController.hasClients) return true;
    final p = scrollController.position;
    if (next ? p.extentAfter == 0 : p.extentBefore == 0) return false;
    scrollController.animateTo(
      (p.pixels + (next ? 1 : -1) * p.viewportDimension * 0.9).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      ),
      duration: ShioriMotion.fast,
      curve: Curves.linear,
    );
    return true;
  }

  void restoreScroll(VoidCallback done) {
    if (restoreScheduled) return;
    restoreScheduled = true;
    Future.delayed(const Duration(milliseconds: 100), () {
      if (scrolled || _closed || !scrollController.hasClients) return;
      scrollController.jumpTo(textScrollExtent * savedProgress);
      onScroll();
      restored();
      done();
    });
  }

  void restored() {
    scrolled = true;
    _countedTo = fraction;
  }

  int get paragraphHere => maxOffset <= 0
      ? 0
      : paragraphAtFraction(extractParagraphs(_html ?? ''), offset / maxOffset);

  void scrollToParagraph(List<String> paragraphs, int index) {
    if (!scrollController.hasClients) return;
    final extent = textScrollExtent;
    scrollController.animateTo(
      (paragraphStartFraction(paragraphs, index) * extent).clamp(0.0, extent),
      duration: ShioriMotion.enter,
      curve: Curves.easeInOut,
    );
  }

  void pauseClock() => _watch.stop();
  void startClock() => _watch.start();

  bool get overtaken => _left.overtaken(_chapter, offset.round());

  ({int characters, int words}) _passed(int seconds) {
    const none = (characters: 0, words: 0);
    if (!scrolled || maxOffset <= 0) return none;
    final from = _countedTo;
    _countedTo = fraction;
    final html = _html;
    if (from == null || html == null || fraction <= from) return none;
    final length = _length ??= textAmount(html);
    final characters = (length.characters * (fraction - from)).round();
    final words = (length.words * (fraction - from)).round();
    return characters + words * 5 > seconds * 100
        ? none
        : (characters: characters, words: words);
  }

  /// Saving before the place is restored would write 0 over it
  void save({bool leaving = false}) {
    final whole = maxOffset == 0;
    // Pictures have no height until loaded
    final loading =
        whole && PaintingBinding.instance.imageCache.pendingImageCount > 0;
    if (scrolled && !loading && !_atOpenedEnd) {
      _readerController.setChapterOffset(
        whole ? 1 : offset,
        whole ? 1 : maxOffset,
        true,
      );
    }
    final seconds = _watch.elapsed.inSeconds;
    final (:characters, :words) = _passed(seconds - _countedSeconds);
    final written = _readerController.setHistoryUpdate(
      elapsedSeconds: seconds - _countedSeconds,
      characters: characters,
      words: words,
      glance:
          _left.glanced(_chapter, offset.round(), seconds - _countedSeconds) ||
          leaving,
    );
    _countedSeconds = seconds;
    unawaited(_left.saved(_chapter, offset.round(), written: written));
  }

  void dispose() {
    _closed = true;
    _rest?.cancel();
    _watch.stop();
    scrollController.dispose();
    rebuild.close();
  }
}
