import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_position.dart';
import 'package:mangayomi/modules/manga_reader/utils/page_image.dart';
import 'package:mangayomi/modules/manga_reader/utils/page_recovery.dart';
import 'package:mangayomi/modules/manga_reader/utils/reading_kind.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/http/custom_extended_image_provider.dart';
import 'package:mangayomi/services/http/page_load_error.dart';
import 'package:mangayomi/services/reader/tall_image_slices.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/utils/chapter_gaps.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';

class PageFeed {
  PageFeed(
    this.at, {
    required this.rebuild,
    required this.onCut,
    required this.onLongStrip,
  }) : _openedChapter = at.chapter.id;

  final ReaderPosition at;

  final void Function(VoidCallback change) rebuild;

  final void Function(int index, int parts) onCut;

  final VoidCallback onLongStrip;

  final int? _openedChapter;
  final _tallPages = TallPages();

  bool get _mounted => at.context.mounted;

  int get preloadAmount => at.ref.read(pagePreloadAmountStateProvider);

  late final recovery = PageRecovery(
    pages: () => at.pages,
    listPages: (chapter) async {
      await ChapterCache().expire(chapter);
      final provider = getChapterPagesProvider(chapter: chapter);
      at.ref.invalidate(provider);
      return at.ref.read(provider.future);
    },
    onRenewed: () async {
      if (!_mounted) return;
      rebuild(() {});
      await WidgetsBinding.instance.endOfFrame;
      if (_mounted) unawaited(prefetch());
    },
  );

  bool atTitleEnd = false;

  bool _loadingNext = false;
  bool get loadingNext => _loadingNext;

  final waitingForNext = ValueNotifier(false);

  int? _lastShown;

  void _noteWaiting() {
    final last = _lastShown ?? at.math.lastActualIndexOnSpread(at.readIndex);
    waitingForNext.value = _loadingNext && last >= at.pages.length - 1;
  }

  int? _nextFailedAfter;

  final transitionOnShow = ValueNotifier(false);

  void shown(int last) {
    _lastShown = last;
    final transition = at.pages[last].isTransitionPage;
    if (transition != transitionOnShow.value) {
      transitionOnShow.value = transition;
      if (transition) unawaited(loadNext(again: true));
    }
    _noteWaiting();
  }

  void preloadAtOpen() {
    if ((at.chapter.archivePath ?? '').isNotEmpty &&
        at.pages.length > preloadAmount) {
      return;
    }
    loadNext();
  }

  Future<void> loadNext({bool again = false}) async {
    if (_loadingNext || atTitleEnd || !_mounted) return;
    final chapter = at.chapter;
    if (_nextFailedAfter == chapter.id && !again) return;
    _loadingNext = true;
    Chapter? next;
    try {
      next = at.controller.readNeighbours().next;
      if (next == null) {
        _endTitle(chapter);
        return;
      }
      if (at.loaded.isChapterLoaded(next)) return;
      _noteWaiting();
      final data = await at.ref.read(
        getChapterPagesProvider(chapter: next).future,
      );
      if (!_mounted) return;
      if (data.uChapDataPreload.isEmpty) {
        _endWithoutNext(chapter, next);
      } else {
        final manga = at.controller.getManga();
        final skips = missingNumbersBetween(
          manga.name ?? '',
          chapter,
          next,
          manga.chapters,
        ).isNotEmpty;
        if (await at.loaded.preloadNextChapter(data, chapter, toSay: skips) &&
            _mounted) {
          rebuild(() {});
        }
      }
    } catch (e, st) {
      _record(e, st);
      if (next != null) _endWithoutNext(chapter, next);
    } finally {
      _loadingNext = false;
      if (_mounted) _noteWaiting();
    }
  }

  void _endTitle(Chapter chapter) {
    try {
      if (at.pages.isEmpty || (at.pages.last.isLastChapter ?? false)) return;
      if (at.loaded.addLastChapterTransition(chapter)) {
        rebuild(() => atTitleEnd = true);
      }
    } catch (e, st) {
      _record(e, st);
    }
  }

  void _endWithoutNext(Chapter chapter, Chapter next) {
    _nextFailedAfter = chapter.id;
    if (_mounted && at.loaded.addNextChapterTransition(chapter, next)) {
      rebuild(() {});
    }
  }

  void _record(Object error, StackTrace stack) => recordError(
    error,
    stack: stack,
    source: 'reader_prefetch',
    level: LogLevel.warning,
  );

  int _round = 0;
  Timer? _later;

  Future<void> prefetch() async {
    final round = ++_round;
    final pages = at.pages;
    if (pages.isEmpty) return;
    final start = at.readIndex.clamp(0, pages.length - 1);
    final last = (start + preloadAmount).clamp(0, pages.length - 1);
    final first = (start - 2).clamp(0, pages.length - 1);

    final queue = [
      for (var i = start; i <= last; i++) i,
      for (var i = start - 1; i >= first; i--) i,
    ];

    Future<void> worker() async {
      while (queue.isNotEmpty) {
        if (round != _round || !_mounted) return;
        final i = queue.removeAt(0);
        if (i < at.pages.length) await fetch(at.pages[i]);
      }
    }

    await Future.wait([worker(), worker(), worker()]);
  }

  Future<void> fetch(UChapDataPreload page) async {
    if (!_mounted || page.isTransitionPage || !recovery.mayFetch(page)) return;
    final url = page.pageUrl?.url;
    try {
      page.resolvedFilePath ??= await page.getLocalFilePath;
      await _measure(page);

      final provider = page.getImageProvider(at.ref, true);
      if (provider is CustomExtendedNetworkImageProvider) {
        final cached = page.resolvedFilePath;
        if (cached != null) {
          final file = File(cached);
          if (await file.exists()) {
            unawaited(file.setLastModified(DateTime.now()).catchError((_) {}));
            if (page.failure != null) page.loadAgain();
            return;
          }
          page.resolvedFilePath = null;
        }
        await provider.getNetworkImageData();
        page.resolvedFilePath ??= await page.getLocalFilePath;
        if (page.failure != null) page.loadAgain();
        await _measure(page);
      }
    } catch (error) {
      if (_mounted) {
        unawaited(recovery.recover(page, PageLoadError.from(error), url));
      }
    }
  }

  Future<void> _measure(UChapDataPreload page) async {
    final path = page.resolvedFilePath;
    if (path == null || !_mounted || !_wantsShapes) return;
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath(path);
      final header = await ui.ImageDescriptor.encoded(buffer);
      if (_mounted) {
        _noteShape(page, header.width.toDouble(), header.height.toDouble());
      }
      header.dispose();
      buffer.dispose();
    } catch (_) {}
  }

  void evictAndPrefetch() {
    at.loaded.evictOldChapters(at.chapter);
    unawaited(prefetch());
  }

  void evictAndPrefetchSoon() {
    _later?.cancel();
    _later = Timer(const Duration(milliseconds: 250), () {
      if (_mounted) evictAndPrefetch();
    });
  }

  bool get _wantsShapes => !isLongStrip(at.controller.getManga());

  void _noteShape(UChapDataPreload page, double width, double height) {
    final number = page.index;
    if (number == null || page.chapter?.id != _openedChapter) return;
    if (!_wantsShapes || !_tallPages.add(number, width, height)) return;
    at.controller.noteLongStrip();
    onLongStrip();
  }

  List<Rect> _cutsOf(UChapDataPreload page) {
    final size = page.imageSize;
    if (size == null || page.animated || at.isDoublePage) return const [];
    if (at.ref.read(splitWidePagesStateProvider) &&
        size.width > size.height * 1.2) {
      final half = (size.width / 2).floorToDouble();
      final left = Rect.fromLTRB(0, 0, half, size.height);
      final right = Rect.fromLTRB(half, 0, size.width, size.height);
      return at.mode.value.isRTL ^ at.ref.read(dualPageInvertStateProvider)
          ? [right, left]
          : [left, right];
    }
    if (at.mode.value.isVerticalContinuous) {
      return tallImageSlices(size.width, size.height);
    }
    return const [];
  }

  bool cutPageOfSize(UChapDataPreload page, double width, double height) {
    if (page.srcRect != null) return false;
    _noteShape(page, width, height);
    page
      ..imageSize = Size(width, height)
      ..loadedWidth = width
      ..loadedHeight = height;
    final cuts = _cutsOf(page);
    if (cuts.isEmpty) return false;
    final index = at.pages.indexOf(page);
    if (index < 0) return true;
    rebuild(() {
      at.loaded.cutPage(index, cuts);
      onCut(index, cuts.length);
    });
    return true;
  }

  int? recut({bool sizesChanged = false}) {
    bool anyCut() => at.pages.any((page) => page.srcRect != null);
    final page = at.page;
    final wereCut = anyCut();
    at.loaded.joinCutPages();
    if (sizesChanged) at.loaded.forgetDecodedPages();
    // Go backwards, a cut shifts the pages after it
    for (var i = at.pages.length - 1; i >= 0; i--) {
      at.loaded.cutPage(i, _cutsOf(at.pages[i]));
    }
    if (page == null || !(wereCut || anyCut())) return null;
    final found = at.pages.indexWhere(
      (p) =>
          p.isTransitionPage == page.isTransitionPage &&
          p.chapter?.id == page.chapter?.id &&
          p.index == page.index,
    );
    return found < 0 ? null : found;
  }

  void dispose() {
    _later?.cancel();
    transitionOnShow.dispose();
    waitingForNext.dispose();
  }
}
