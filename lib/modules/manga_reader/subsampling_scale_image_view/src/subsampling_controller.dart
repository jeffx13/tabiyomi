import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:shiori/shiori.dart';

import 'package:mangayomi/modules/manga_reader/subsampling_scale_image_view/src/page_viewport.dart';
import 'package:mangayomi/modules/manga_reader/subsampling_scale_image_view/src/row_pan.dart';

abstract interface class SubsamplingPageView {
  PageViewport get viewport;

  bool get isLaidOut;

  bool get isReady;

  bool get isQuickZooming;

  void reset();
}

class SubsamplingScaleImageViewController extends ChangeNotifier {
  SubsamplingPageView? _view;

  void attach(SubsamplingPageView view) => _view = view;

  /// A replacement view attaches before the old one is disposed
  void detach(SubsamplingPageView view) {
    if (identical(_view, view)) _view = null;
  }

  void viewChanged() => notifyListeners();

  bool get isReady => _view?.isReady ?? false;
  double get scale => _view?.viewport.scale ?? 1.0;

  bool get isQuickZooming => _view?.isQuickZooming ?? false;
  double get minScale => _view?.viewport.minScale ?? 1.0;
  int get sWidth => _view?.viewport.sWidth ?? 0;
  int get sHeight => _view?.viewport.sHeight ?? 0;

  ui.Size get viewSize => _view?.viewport.size ?? ui.Size.zero;

  int get rotation => _view?.viewport.rotation ?? 0;

  PageViewport? get _laidOut {
    final view = _view;
    return view != null && view.isLaidOut ? view.viewport : null;
  }

  ui.Offset? get center => _laidOut?.center;

  void resetScaleAndCenter() => _view?.reset();

  void animateScaleAndCenter(
    double scale,
    ui.Offset center, {
    Duration duration = ShioriMotion.enter,
    bool withinEdges = true,
  }) {
    final viewport = _laidOut;
    if (viewport == null) return;
    final to = viewport.clampScale(scale);
    viewport.animateTo(
      to,
      viewport.translationFor(to, center, withinEdges: withinEdges),
      duration,
    );
  }

  bool canPanLeft() {
    final viewport = _laidOut;
    return viewport != null && max(0.0, -viewport.translation.dx) > 1.0;
  }

  bool canPanRight() {
    final viewport = _laidOut;
    if (viewport == null) return false;
    final right =
        viewport.shownSize.width +
        viewport.translation.dx -
        viewport.size.width;
    return right > 1.0;
  }

  bool canPanUp() {
    final viewport = _laidOut;
    return viewport != null && -viewport.translation.dy > 1.0;
  }

  bool canPanDown() {
    final viewport = _laidOut;
    if (viewport == null) return false;
    final below =
        viewport.shownSize.height +
        viewport.translation.dy -
        viewport.size.height;
    return below > 1.0;
  }

  void panLeft() => _panAcross(-1);

  void panRight() => _panAcross(1);

  void _panAcross(int screens) {
    final viewport = _laidOut;
    if (viewport == null) return;
    animateScaleAndCenter(
      viewport.scale,
      viewport.center.translate(
        screens * viewport.size.width / viewport.scale,
        0,
      ),
      duration: ShioriMotion.standard,
    );
  }

  void panToRow({required bool down, required bool rightToLeft}) {
    final viewport = _laidOut;
    if (viewport == null) return;
    final scale = viewport.clampScale(viewport.scale);
    final target = rowPanTarget(
      translation: viewport.translation,
      shown: viewport.shownSize,
      view: viewport.size,
      down: down,
      rightToLeft: rightToLeft,
    );
    viewport.animateTo(
      scale,
      viewport.clampTranslation(target, scale),
      ShioriMotion.standard,
    );
  }

  void panBy(ui.Offset delta) {
    final viewport = _laidOut;
    if (viewport == null) return;
    final scale = viewport.clampScale(viewport.scale);
    viewport.moveTo(
      scale,
      viewport.clampTranslation(viewport.translation - delta, scale),
    );
  }
}
