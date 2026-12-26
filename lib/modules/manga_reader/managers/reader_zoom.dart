import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_position.dart';
import 'package:mangayomi/modules/manga_reader/subsampling_scale_image_view/subsampling_scale_image_view.dart'
    as ssiv;
import 'package:mangayomi/modules/manga_reader/utils/double_page_zoom_pan.dart';
import 'package:mangayomi/modules/manga_reader/widgets/strip_zoom.dart';
import 'package:photo_view/photo_view.dart';

class ReaderZoom {
  ReaderZoom(this.at, {required TickerProvider vsync, required this.onChanged})
    : _pan = DoublePagePanAnimator(vsync);

  final ReaderPosition at;

  final VoidCallback onChanged;

  final pages = <int, ssiv.SubsamplingScaleImageViewController>{};

  final spreads = <int, PhotoViewController>{};

  final _spreadBaseScale = <int, double>{};
  final DoublePagePanAnimator _pan;

  final strip = StripZoomHandle();

  bool isZoomed = false;

  PhotoViewController? get _spread => spreads[at.currentIndex];

  ssiv.SubsamplingScaleImageViewController? get page =>
      pages[at.math.pageViewToActualIndex(at.currentIndex)];

  ssiv.SubsamplingScaleImageViewController pageController(int index) =>
      pages.putIfAbsent(
        index,
        () => ssiv.SubsamplingScaleImageViewController()
          ..addListener(() {
            if (index == at.math.pageViewToActualIndex(at.currentIndex)) {
              update();
            }
          }),
      );

  void spreadController(
    int index,
    PhotoViewController controller,
    bool attached,
  ) {
    if (attached) {
      spreads[index] = controller;
    } else if (identical(spreads[index], controller)) {
      // A rebuilt spread registers before the old controller is disposed
      spreads.remove(index);
    }
  }

  bool panSpread({required bool forward}) {
    final spread = _spread;
    if (spread == null) return true;
    final width = MediaQuery.of(at.context).size.width;
    final target = spreadPanTarget(
      dx: spread.position.dx,
      maxX: width * ((spread.scale ?? 1.0) - 1.0) / 2.0,
      step: width * 0.4,
      towardPositive: at.mode.value.isRTL == forward,
    );
    if (target == null) return false;
    _pan.animateTo(controllerLookup: () => _spread, targetDx: target);
    return true;
  }

  void zoomBy(double factor) {
    if (at.mode.value.isContinuous) return strip.zoomBy(factor);
    final index = at.currentIndex;
    final spread = _spread;
    if (at.isDoublePage && spread != null) {
      final current = spread.scale ?? 1.0;
      final base = _spreadBaseScale[index] ??= current;
      final next = (current * factor).clamp(base, base * 8);
      if (next <= base * 1.01) {
        _spreadBaseScale.remove(index);
        spread.reset();
      } else {
        spread.scale = next;
      }
      return;
    }
    final view = page;
    if (view == null || !view.isReady) return;
    final next = (view.scale * factor).clamp(view.minScale, view.minScale * 8);
    view.animateScaleAndCenter(
      next,
      view.center ?? Offset(view.sWidth / 2, view.sHeight / 2),
    );
  }

  void reset() {
    if (at.mode.value.isContinuous) return strip.reset();
    final spread = _spread;
    if (at.isDoublePage && spread != null) {
      _spreadBaseScale.remove(at.currentIndex);
      spread.reset();
      return;
    }
    page?.resetScaleAndCenter();
  }

  void update() {
    if (!at.context.mounted) return;
    final zoomed = _isZoomed(at.currentIndex);
    if (isZoomed == zoomed) return;
    isZoomed = zoomed;
    onChanged();
  }

  bool _isZoomed(int index) {
    if (at.isDoublePage) return (spreads[index]?.scale ?? 1) > 1.01;
    final view = pages[index];
    if (view == null) return false;
    // Quick zoom counts as zoomed, else the PageView takes the drag
    return view.scale > view.minScale * 1.01 || view.isQuickZooming;
  }

  void fitPagesLeft() {
    final shown = at.currentIndex;
    for (final MapEntry(key: index, value: view) in pages.entries) {
      if (index != shown && _isZoomed(index)) view.resetScaleAndCenter();
    }
    for (final MapEntry(key: index, value: spread) in spreads.entries) {
      if (index != shown && (spread.scale ?? 1) > 1.01) {
        spread
          ..scale = 1
          ..position = Offset.zero;
      }
    }
  }

  void dispose() {
    _pan.dispose();
    for (final controller in pages.values) {
      controller.dispose();
    }
    pages.clear();
  }
}
