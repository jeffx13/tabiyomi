import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/downloads/download_ahead.dart';
import 'package:mangayomi/modules/reader_common/novel_reader_controller_provider.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/speech_html.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/get_html_content.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

typedef NovelSpokenMarks = ({int paragraph, int wordStart, int wordEnd});

const NovelSpokenMarks _unmarked = (paragraph: -1, wordStart: -1, wordEnd: -1);

class NovelVoice {
  NovelVoice(
    this._context,
    this._ref,
    this._readerController,
    this._chapter, {
    required this._changed,
    required this._follow,
    required this._openNext,
  });

  final BuildContext _context;
  final WidgetRef _ref;
  final NovelReaderController _readerController;
  final Chapter _chapter;

  final VoidCallback _changed;

  final ValueChanged<int> _follow;

  final Future<bool> Function() _openNext;

  static NovelTtsService get _tts => NovelTtsService.instance;

  bool shown = false;

  final marks = ValueNotifier(_unmarked);
  final _subscriptions = <StreamSubscription<Object?>>[];

  late Chapter _spoken = _readerController.chapter;

  bool _handingOff = false;

  int? _readOnAt;

  int? _readingOnFrom;

  bool get _readingHere => _spoken.id == _chapter.id;

  bool get _away => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.paused ||
    AppLifecycleState.hidden ||
    AppLifecycleState.detached => true,
    _ => false,
  };

  void start() {
    _subscriptions.addAll([
      _tts.paragraphIndexStream.listen((i) {
        if (!_readingHere) return;
        marks.value = (paragraph: i, wordStart: -1, wordEnd: -1);
        _follow(i);
      }),
      _tts.stateStream.listen((s) {
        if (s == TtsState.stopped) marks.value = _unmarked;
      }),
      _tts.wordProgressStream.listen((word) {
        if (!_readingHere) return;
        marks.value = (
          paragraph: word.paragraphIndex,
          wordStart: word.startOffset,
          wordEnd: word.endOffset,
        );
      }),
      _tts.chapterDoneStream.listen(_readOn),
    ]);
    _readingOnFrom = _tts.readOnFrom;
    _tts.readOnFrom = null;
  }

  void textArrived() {
    if (_readingOnFrom == null || !readAloudAvailable) return;
    _readOnAt = _readingOnFrom;
    _readingOnFrom = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_context.mounted) return;
      shown = true;
      _changed();
    });
  }

  int startParagraph(int onScreen) {
    final at = _readOnAt;
    _readOnAt = null;
    return at ?? onScreen;
  }

  void toggle() {
    if (shown) _tts.stop();
    shown = !shown;
    _changed();
  }

  void close() {
    if (!_context.mounted) return;
    shown = false;
    _changed();
  }

  Future<void> _readOn(bool skipped) async {
    if (!_context.mounted || _handingOff) return;
    _readerController.setChapterOffset(
      1,
      1,
      true,
      of: _readingHere ? null : _spoken,
    );
    if (!skipped && !_ref.read(ttsReadOnStateProvider)) return;
    if (_away || !_readingHere) return _readOnUnseen();
    _handingOff = true;
    _tts.readOnFrom = 0;
    if (!await _openNext()) {
      _handingOff = false;
      _tts.readOnFrom = null;
    }
  }

  Future<void> _readOnUnseen() async {
    try {
      for (
        var next = _readerController.chapterAfter(_spoken);
        next != null;
        next = _readerController.chapterAfter(next)
      ) {
        final (html, _) = await _ref.read(
          getHtmlContentProvider(chapter: next).future,
        );
        if (!_context.mounted) return;
        if (extractParagraphs(html).isEmpty) {
          _readerController.setChapterOffset(1, 1, true, of: next);
          continue;
        }
        _spoken = next;
        unawaited(downloadAhead(_ref, next));
        unawaited(_readerController.setHistoryUpdate(of: next));
        unawaited(_tts.speak(html));
        AppLogger.log('[read aloud] on to ${next.name} while away');
        break;
      }
    } catch (e) {
      AppLogger.log('[read aloud] could not read on: $e');
    }
    if (_context.mounted && !_away) catchUp();
  }

  void catchUp() {
    if (!_context.mounted || _handingOff || _readingHere) return;
    final total = _tts.paragraphs.length;
    if (total > 0) {
      _readerController.setChapterOffset(
        _tts.currentIndex.toDouble(),
        total.toDouble(),
        true,
        of: _spoken,
      );
    }
    _handingOff = true;
    if (_tts.state == TtsState.playing) _tts.readOnFrom = _tts.currentIndex;
    unawaited(_tts.stop());
    ReaderChapterNavigation.markNavigatingToChapter();
    unawaited(
      pushReplacementMangaReaderView(context: _context, chapter: _spoken).then((
        opened,
      ) {
        _handingOff = opened;
        if (opened) return;
        _tts.readOnFrom = null;
        _spoken = _chapter;
      }),
    );
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    marks.dispose();
    if (!_handingOff) _tts.stop();
  }
}
