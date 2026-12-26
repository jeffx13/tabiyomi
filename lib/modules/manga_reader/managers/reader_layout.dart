import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga_reader/managers/page_feed.dart';
import 'package:mangayomi/modules/manga_reader/managers/place_keeper.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_chrome.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_position.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_views.dart';
import 'package:mangayomi/modules/manga_reader/utils/reading_kind.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';

class ReaderLayout {
  ReaderLayout(
    this.at,
    this.views,
    this.feed,
    this.chrome,
    this.place, {
    required this.rebuild,
    required this.onAutoScroll,
  });

  final ReaderPosition at;
  final ReaderViews views;
  final PageFeed feed;
  final ReaderChrome chrome;
  final PlaceKeeper place;

  final void Function(VoidCallback change) rebuild;

  final VoidCallback onAutoScroll;

  late final autoScroll = ValueNotifier(at.controller.autoScrollValues().$1);
  late final autoScrollPage = ValueNotifier(autoScroll.value);
  late final scrollSpeed = ValueNotifier(at.controller.autoScrollValues().$2);

  void saveAutoScroll(bool enabled, double offset) =>
      at.controller.setAutoScroll(enabled, offset);

  void setMode(ReaderMode value, {bool fromUser = false}) {
    final showZones =
        fromUser || at.ref.read(showNavigationOverlayOnStartStateProvider);
    if (fromUser) at.controller.setReaderMode(value);

    if (!value.isContinuous) place.spot = null;
    rebuild(() {
      at.mode.value = value;
      if (showZones) chrome.showZones();
      views.stayOn(feed.recut() ?? at.readIndex);
    });
    // Must run after the mode is set, auto-scroll checks it
    if (!value.isVerticalContinuous) {
      autoScroll.value = false;
    } else if (autoScrollPage.value) {
      autoScroll.value = true;
    }
    if (fromUser) chrome.hideZonesSoon();
  }

  void setDefaultMode(ReaderMode mode) {
    if (isLongStrip(at.controller.getManga())) {
      at.ref.read(stripReadingModeStateProvider.notifier).set(mode);
    } else {
      at.ref.read(defaultReadingModeStateProvider.notifier).set(mode);
    }
    at.controller.setReaderMode(null);
  }

  void useDefaultMode() {
    at.controller.setReaderMode(null);
    // getReaderMode would return the old mode, the write is still queued
    setMode(at.controller.defaultReaderMode);
  }

  void _takeOwnMode() {
    final mode = at.controller.getReaderMode();
    if (mode != at.mode.value) setMode(mode);
  }

  void followLongStrip() {
    // A cached picture reports its size during build, so defer
    scheduleMicrotask(() {
      if (!at.context.mounted) return;
      if (at.controller.getReaderMode() == at.mode.value) return;
      _takeOwnMode();
      chrome.hint(chapter: false);
    });
  }

  void recut({bool sizesChanged = false}) => rebuild(() {
    final found = feed.recut(sizesChanged: sizesChanged);
    if (found != null) views.stayOn(found);
  });

  void pageCut(int index, int parts) {
    final held = at.controller.onlyEndShown ? 1 : 0;
    final moved = index < at.readIndex + held ? parts - 1 : 0;
    if (!at.mode.value.isContinuous) {
      if (moved > 0) views.stayOn(at.readIndex + moved);
      return;
    }
    views.stripPageCut(index, parts, moved: moved, held: held);
  }

  /// Delayed so pages don't re-pair during the page turn
  void widePageLoaded() {
    Future.delayed(const Duration(milliseconds: 300), () {
      if (!at.context.mounted) return;
      rebuild(() {
        if (at.math.actualToPageViewIndex(at.readIndex) != at.currentIndex) {
          views.stayOn(at.readIndex);
        }
      });
    });
  }

  void toggleDoublePage() {
    final picked = at.pageMode == PageMode.onePage
        ? PageMode.doublePage
        : PageMode.onePage;
    rebuild(() {
      if (at.ref.read(doublePageAutoStateProvider)) {
        ReaderPosition.pickedWhileAuto = picked;
      } else {
        at.controller.setPageMode(picked);
        at.configuredPageMode = picked;
      }
    });
  }

  PageMode? _lastPageMode;

  PageMode pageModeOn(Orientation orientation) {
    at.orientation = orientation;
    final mode = at.pageMode;
    final changed = _lastPageMode != null && _lastPageMode != mode;
    _lastPageMode = mode;
    if (changed) views.stayOn(feed.recut() ?? at.readIndex);
    return mode;
  }

  void watchSettings(WidgetRef ref) {
    for (final kind in [
      defaultReadingModeStateProvider,
      stripReadingModeStateProvider,
    ]) {
      ref.listen<ReaderMode>(kind, (_, _) => _takeOwnMode());
    }
    ref.listen<bool>(cropBordersStateProvider, (_, _) {
      recut(sizesChanged: true);
    });
    for (final cuts in [
      splitWidePagesStateProvider,
      dualPageInvertStateProvider,
    ]) {
      ref.listen<bool>(cuts, (_, _) => recut());
    }
    ref.listen<bool>(doublePageSingleFirstPageStateProvider, (_, _) {
      if (at.isDoublePage) rebuild(() => views.stayOn(at.readIndex));
    });
  }

  void dispose() {
    autoScroll.dispose();
    autoScrollPage.dispose();
    scrollSpeed.dispose();
  }
}
