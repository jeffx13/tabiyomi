import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:mangayomi/modules/manga_reader/managers/place_keeper.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_position.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_views.dart';
import 'package:mangayomi/modules/manga_reader/widgets/reader_back_chip.dart';
import 'package:mangayomi/providers/l10n_providers.dart';

class PageCounter {
  PageCounter(this.at, this.views, this.place) {
    number.addListener(_announce);
    number.addListener(_countSinceJump);
    wayBack.addListener(() {
      if (wayBack.value == null) _endPeek();
    });
  }

  final ReaderPosition at;
  final ReaderViews views;
  final PlaceKeeper place;

  late final number = ValueNotifier(at.openedAt);

  late int? _chapterId = at.chapter.id;

  final dragged = ValueNotifier<int?>(null);
  int? _dragFrom;

  final wayBack = WayBack();

  int? _jumpedTo;

  void offerWayBack() {
    wayBack.offer(at.readingPlace, shown: number.value);
  }

  void update() {
    final page = at.page;
    if (page == null) return;
    final index = page.index;
    if (_jumpedTo case final to? when to != index && to != at.lastPageShown) {
      _endPeek();
    }
    if (index == null) return;
    if (number.value == index && _chapterId == at.chapter.id) return;
    _chapterId = at.chapter.id;
    number.value = index;
    if (wayBack.value == null) at.controller.visiting = false;
    at.controller.setPageIndex(
      at.lastPageShown ?? index,
      false,
      at.urlModel.pageUrls,
      whole: at.showsWholePages,
    );
    place.saveSoon();
  }

  void goTo(int target) {
    final actual = at.indexOfPage(target);
    if (actual == -1) return;
    views.navigated();
    final index = at.math.actualToPageViewIndex(actual);
    at.show(index);
    views.jumpTo(index);
    // Reset so a slider-dragged page still counts as turned and gets saved
    at.noteEndLeft(at.math.lastActualIndexOnSpread(at.readIndex));
    _chapterId = null;
    update();
  }

  void jumpTo(int target, {int? from}) {
    final left = from ?? number.value;
    _jumpedTo = null;
    at.controller.peek();
    goTo(target);
    wayBack.jumped(from: left, to: target, shown: number.value);
    if (wayBack.value == null) return _endPeek();
    unawaited(_settle());
  }

  Future<void> _settle() async {
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    if (at.context.mounted) _jumpedTo = number.value;
  }

  void goBack(int target) {
    _endPeek(counts: false);
    wayBack.drop();
    goTo(target);
  }

  void _endPeek({bool counts = true}) {
    _jumpedTo = null;
    at.controller.endPeek(at.urlModel.pageUrls, counts: counts);
  }

  void drag(int value) {
    if (dragged.value == null) _dragFrom = number.value;
    dragged.value = value;
    number.value = value;
  }

  void release(int value) {
    dragged.value = null;
    jumpTo(value, from: _dragFrom);
  }

  void _countSinceJump() {
    if (dragged.value == null) wayBack.shows(number.value);
  }

  void _announce() {
    final context = at.context;
    if (!context.mounted || !MediaQuery.accessibleNavigationOf(context)) return;
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        context.l10n.page_of(number.value + 1, at.urlModel.pageUrls.length),
        Directionality.of(context),
      ),
    );
  }

  void dispose() {
    number.dispose();
    dragged.dispose();
    wayBack.dispose();
  }
}
