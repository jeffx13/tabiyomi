import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_position.dart';
import 'package:mangayomi/modules/manga_reader/utils/reader_motion.dart';
import 'package:mangayomi/modules/manga_reader/utils/strip_spot.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

class ReaderViews {
  ReaderViews(this.at, {required this.openSpot});

  final ReaderPosition at;

  final double? openSpot;

  final list = ListController();
  final strip = ScrollController();
  late final pager = PageController(initialPage: at.currentIndex);

  bool _opening = false;
  int? _openingAt;

  bool jumping = false;

  bool _moving = false;

  void holdOpening() {
    _opening = true;
    _openingAt = at.currentIndex;
  }

  void navigated() {
    _opening = false;
    _openingAt = null;
  }

  /// A place inside a page can't be found before the page has its height
  bool get landing {
    final target = _openingAt;
    if (!_opening || target == null || (openSpot ?? 0) <= 0) return false;
    if (!at.mode.value.isContinuous || at.isDoublePage) return false;
    final page = at.pages.elementAtOrNull(target);
    return page != null &&
        !page.isTransitionPage &&
        page.srcRect == null &&
        page.decodedImage == null &&
        page.failure == null;
  }

  void jumpTo(int index) {
    jumping = true;
    final spot = _opening ? openSpot ?? 0.0 : 0.0;
    if (spot > 0 &&
        at.mode.value.isContinuous &&
        !at.isDoublePage &&
        index < at.pages.length &&
        list.isAttached &&
        strip.hasClients) {
      jumpToStripSpot(list, strip, at.pages, index, spot);
    } else {
      _jump(index, alignment: at.atEnd && _opening ? 1 : 0);
    }
    jumping = false;
  }

  void _jump(int index, {required double alignment}) {
    if (index < 0) return;
    if (!at.mode.value.isContinuous) {
      if (pager.hasClients) pager.jumpToPage(index);
      return;
    }
    if (!list.isAttached || !strip.hasClients) return;
    if (index == 0 && alignment == 0) {
      // jumpTo(0) keeps the first page clear of the notch
      strip.jumpTo(0);
    } else {
      list.jumpToItem(
        index: index,
        scrollController: strip,
        alignment: alignment,
      );
    }
  }

  void stayOn(int actual) {
    final index = at.math.actualToPageViewIndex(actual);
    at.show(index);
    _moving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!at.context.mounted) return;
      jumpTo(index);
      WidgetsBinding.instance.addPostFrameCallback((_) => _moving = false);
    });
  }

  void pageLoaded() {
    if (!_opening || !at.mode.value.isContinuous) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!at.context.mounted || !_opening) return;
      if (_openingAt case final target?) jumpTo(target);
    });
  }

  void stripPageCut(
    int index,
    int parts, {
    required int moved,
    required int held,
  }) {
    if (list.isAttached) {
      list.removeItem(index);
      for (var i = 0; i < parts; i++) {
        list.addItem(index + i);
      }
    }
    at.show(at.currentIndex + moved);
    if (_openingAt case final target? when index < target + held) {
      _openingAt = target + parts - 1;
    }
  }

  (int, int)? stripShown({required bool dragging}) {
    if (_moving || !list.isAttached) return null;
    final range = list.visibleRange;
    if (range == null) return null;
    final last = range.$2;
    if (_opening) {
      if (!dragging) {
        if (_openingAt case final target?) {
          at.show(target);
          if ((openSpot ?? 0) > 0) jumpTo(target);
        }
        return null;
      }
      navigated();
    }
    if (last >= at.math.pageViewPageCount) return null;
    return (firstOnShow(list, strip.position, range.$1, last), last);
  }

  void slideTo(int index, {required bool animate}) {
    if (index < 0 || !pager.hasClients) return;
    if (!animate) return pager.jumpToPage(index);
    final position = pager.position;
    final from = pager.page ?? index.toDouble();
    final duration = ReaderMotion.settle(
      distance: (index - from) * position.viewportDimension,
      extent: position.viewportDimension,
    );
    if (duration == Duration.zero) return;
    pager.animateToPage(
      index,
      duration: duration,
      curve: ReaderMotion.quinticOut,
    );
  }

  void dispose() {
    strip.dispose();
    list.dispose();
    pager.dispose();
  }
}
