import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga_reader/managers/chapter_switch.dart';
import 'package:mangayomi/modules/manga_reader/managers/page_counter.dart';
import 'package:mangayomi/modules/manga_reader/managers/page_feed.dart';
import 'package:mangayomi/modules/manga_reader/managers/place_keeper.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_chrome.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_position.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_views.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_zoom.dart';
import 'package:mangayomi/modules/manga_reader/utils/reader_page_index_math.dart';
import 'package:mangayomi/modules/manga_reader/utils/strip_spot.dart';

class PageArrivals {
  PageArrivals(
    this.at, {
    required this.views,
    required this.zoom,
    required this.feed,
    required this.chrome,
    required this.counter,
    required this.chapters,
    required this.place,
    required this.rebuild,
    required this.isDragging,
  });

  final ReaderPosition at;
  final ReaderViews views;
  final ReaderZoom zoom;
  final PageFeed feed;
  final ReaderChrome chrome;
  final PageCounter counter;
  final ReaderChapterSwitch chapters;
  final PlaceKeeper place;

  final void Function(VoidCallback change) rebuild;

  final bool Function() isDragging;

  void turned(int index) {
    final changed = at.currentIndex != index;
    at.show(index);
    _followChapter();
    at.noteEndLeft(at.math.lastActualIndexOnSpread(at.readIndex));
    zoom.update();

    if (changed) {
      unawaited(chrome.flash());
      feed.recovery.approach(at.readIndex);
    }
    counter.update();

    if (at.pages.length - 1 - at.readIndex <= feed.preloadAmount) {
      unawaited(feed.loadNext());
    }
    feed.shown(at.math.lastActualIndexOnSpread(at.readIndex));
    feed.evictAndPrefetch();
  }

  bool _scrollNoted = false;

  void scrolled() {
    if (_scrollNoted) return;
    _scrollNoted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollNoted = false;
      if (at.context.mounted) _takeStrip();
    });
  }

  void _takeStrip() {
    final shown = views.stripShown(dragging: isDragging());
    if (shown == null) return;
    final (first, last) = shown;
    final changed = at.currentIndex != first;
    at.show(first);
    place.spot = at.mode.value.isContinuous && !at.isDoublePage
        ? stripSpot(views.list, views.strip.position, at.pages, at.readIndex)
        : null;
    if (changed) {
      unawaited(chrome.flash());
      feed.recovery.approach(at.readIndex);
    }
    _followChapter();

    // Once per page, every frame makes strips stutter
    final math = at.math;
    if (changed && math.pageViewPageCount - 1 - last <= feed.preloadAmount) {
      unawaited(feed.loadNext());
    }
    final lastShown = math.lastActualIndexOnSpread(
      math.pageViewToActualIndex(last),
    );
    feed.shown(lastShown);

    at.noteEndLeft(lastShown);
    counter.update();
    if (chapterEndShown(
      at.pages,
      at.readIndex,
      lastShown,
      atEnd: views.strip.position.extentAfter < 1,
    )) {
      at.controller.setPageIndex(
        at.controller.getCachedPageLength(at.urlModel.pageUrls) - 1,
        false,
        at.urlModel.pageUrls,
      );
    }
    if (changed) feed.evictAndPrefetchSoon();
  }

  void _followChapter() {
    if (!chapters.follow(number: counter.number.value)) return;
    rebuild(() {});
    unawaited(_goPastEnd());
    counter.wayBack.drop();
    if (!at.mode.value.isContinuous) chrome.hint(chapter: true);
  }

  Future<void> chaptersChanged() {
    rebuild(chapters.look);
    return _goPastEnd();
  }

  Future<void> _goPastEnd() async {
    final next = chapters.beside.next;
    if (!feed.atTitleEnd || next == null || at.loaded.isChapterLoaded(next)) {
      return;
    }
    feed.atTitleEnd = false;
    await feed.loadNext(again: true);
    if (at.context.mounted && !at.mode.value.isContinuous) {
      turned(at.currentIndex);
    }
  }
}
