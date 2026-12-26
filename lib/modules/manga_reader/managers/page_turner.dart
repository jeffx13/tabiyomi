import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga_reader/managers/panel_reading.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_position.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_views.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_zoom.dart';
import 'package:mangayomi/modules/manga_reader/utils/reader_motion.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:shiori/shiori.dart';

class PageTurner {
  PageTurner(this.at, this.views, this.zoom, {required this.turnBack});

  final ReaderPosition at;
  final ReaderViews views;
  final ReaderZoom zoom;

  final VoidCallback turnBack;

  PanelReading? panels;

  DateTime _lastWheelTurn = DateTime.fromMillisecondsSinceEpoch(0);

  void turn({required bool forward}) {
    switch (panels?.step(forward: forward)) {
      case PanelStep.within:
        return;
      case PanelStep.beyond:
        return _move(forward: forward, pan: false);
      case PanelStep.off || null:
    }
    final zoomedSpread = zoom.isZoomed && zoom.spreads[at.currentIndex] != null;
    if (zoomedSpread && zoom.panSpread(forward: forward)) return;
    _move(forward: forward);
  }

  void _move({required bool forward, bool pan = true}) {
    final animate =
        at.ref.read(animatePageTransitionsStateProvider) &&
        !ShioriMotion.reducedOf(at.context);
    views.navigated();

    if (at.mode.value.isContinuous) {
      return _scroll(forward: forward, animate: animate);
    }
    if (pan &&
        at.ref.read(navigateToPanStateProvider) &&
        _pan(forward: forward)) {
      return;
    }
    final index = at.currentIndex;
    if (forward) {
      if (index < at.math.pageViewPageCount - 1) {
        views.slideTo(index + 1, animate: animate);
      }
    } else if (index == 0) {
      turnBack();
    } else {
      views.slideTo(index - 1, animate: animate);
    }
  }

  void _scroll({required bool forward, required bool animate}) {
    final size = MediaQuery.sizeOf(at.context);
    final extent = at.mode.value.isHorizontalContinuous
        ? size.width
        : size.height;
    final strip = views.strip;
    if (!strip.hasClients) return;
    final from = strip.offset;
    final start = strip.position.minScrollExtent;
    if (!forward && from <= start) return turnBack();
    final target = (from + extent * 0.75 * (forward ? 1 : -1)).clamp(
      start,
      strip.position.maxScrollExtent,
    );
    if (!animate) return strip.jumpTo(target);
    strip.animateTo(
      target,
      duration: ReaderMotion.scroll(distance: target - from, extent: extent),
      curve: ReaderMotion.quinticOut,
    );
  }

  bool _pan({required bool forward}) {
    final view = zoom.page;
    if (view == null || !view.isReady) return false;
    final rightToLeft = at.mode.value.isRTL;
    if (forward != rightToLeft) {
      if (view.canPanRight()) {
        view.panRight();
        return true;
      }
    } else if (view.canPanLeft()) {
      view.panLeft();
      return true;
    }
    if (forward ? view.canPanDown() : view.canPanUp()) {
      view.panToRow(down: forward, rightToLeft: rightToLeft);
      return true;
    }
    return false;
  }

  void onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed) {
      final dy = event.scrollDelta.dy;
      if (dy != 0) zoom.zoomBy(dy < 0 ? 1.2 : 1 / 1.2);
      return;
    }
    if (zoom.isZoomed) return _scrollZoomed(event.scrollDelta);
    final delta = event.scrollDelta.dy.abs() >= event.scrollDelta.dx.abs()
        ? event.scrollDelta.dy
        : event.scrollDelta.dx;
    if (delta.abs() < 4) return;
    final now = DateTime.now();
    if (now.difference(_lastWheelTurn) < const Duration(milliseconds: 250)) {
      return;
    }
    _lastWheelTurn = now;
    if (delta < 0 && at.currentIndex == 0) return;
    _move(forward: delta > 0);
  }

  void _scrollZoomed(Offset delta) {
    final spread = zoom.spreads[at.currentIndex];
    if (spread != null) {
      spread.position = spread.position - delta;
      return;
    }
    final view = zoom.page;
    if (view != null && view.isReady) view.panBy(delta);
  }
}
