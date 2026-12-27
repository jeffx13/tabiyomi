import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/manga_reader/managers/chapter_preload_manager.dart';
import 'package:mangayomi/modules/manga_reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/modules/manga_reader/utils/reader_page_index_math.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/reader/page_ground.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:shiori/shiori.dart';

class ReaderPosition {
  ReaderPosition({
    required this.ref,
    required this.context,
    required this.chapter,
    required this.urlModel,
    required this.atEnd,
    this.place,
    this.visit,
  }) {
    // Load pages before any index is read, double page mode needs them
    loaded.initialize(urlModel.uChapDataPreload);
    controller.onlyEndShown = atEnd;
    controller.visiting = visit != null;
  }

  final WidgetRef ref;
  final BuildContext context;

  final bool atEnd;

  final PlaceInChapter? place;

  final int? visit;

  final loaded = ChapterPreloadManager();
  List<UChapDataPreload> get pages => loaded.pages;

  Chapter chapter;
  GetChapterPagesModel urlModel;
  late ReaderController controller = ref.read(
    readerControllerProvider(chapter: chapter).notifier,
  );

  late final mode = ValueNotifier(controller.getReaderMode());

  late PageMode configuredPageMode = controller.getPageMode();
  Orientation? orientation;

  static PageMode? pickedWhileAuto;

  PageMode get pageMode {
    if (!ref.read(doublePageAutoStateProvider)) return configuredPageMode;
    if (pickedWhileAuto case final picked?) return picked;
    // Also called before the first build, so don't depend on MediaQuery
    final turned =
        orientation ??
        context.getInheritedWidgetOfExactType<MediaQuery>()?.data.orientation;
    return switch (turned) {
      Orientation.landscape => PageMode.doublePage,
      Orientation.portrait => PageMode.onePage,
      null => configuredPageMode,
    };
  }

  bool get isDoublePage =>
      pageMode == PageMode.doublePage && !mode.value.isHorizontalContinuous;

  ReaderPageIndexMath get math => ReaderPageIndexMath(
    isDoublePageActive: isDoublePage,
    singleFirst: ref.read(doublePageSingleFirstPageStateProvider),
    pages: pages,
  );

  /// The saved page can be past the end if the source has fewer now
  late final int openedAt = _within(
    atEnd
        ? urlModel.uChapDataPreload.length
        : visit ?? place?.page ?? controller.getPageIndex(),
  );

  double? get openedSpot {
    if (atEnd || visit != null) return null;
    if (place case final place?) return place.spot;
    return controller.incognitoMode ? null : chapter.spotToResume();
  }

  late final int readingPlace = _within(controller.getPageIndex());

  int _within(int page) =>
      min(page, max(0, urlModel.uChapDataPreload.length - 1));

  late int readIndex = openedAt;

  late int currentIndex = math.actualToPageViewIndex(openedAt);
  late final shownIndex = ValueNotifier<int?>(currentIndex);

  void show(int index) {
    currentIndex = index;
    shownIndex.value = index;
    readIndex = math.pageViewToActualIndex(index);
  }

  UChapDataPreload? get page =>
      readIndex < pages.length ? pages[readIndex] : null;

  bool get showsWholePages => !mode.value.isContinuous;

  int? get lastPageShown =>
      pages[math.lastActualIndexOnSpread(readIndex)].index;

  int indexOfPage(int number) => pages.indexWhere(
    (p) =>
        !p.isTransitionPage && p.chapter?.id == chapter.id && p.index == number,
  );

  String pageLabel(int index) => math.chapterPageLabel(index, chapter.id);

  ValueListenable<PageGround?>? pageUnderBars() {
    final shown = page;
    return shown == null || shown.isTransitionPage ? null : shown.ground;
  }

  ValueListenable<PageGround?>? ground() {
    final shown = page;
    if (ref.read(backgroundColorStateProvider) != BackgroundColor.automatic ||
        mode.value.isContinuous ||
        shown == null) {
      return null;
    }
    if (!shown.isTransitionPage) return shown.ground;
    final own = context.shiori.color.ink0.toARGB32();
    return AlwaysStoppedAnimation((color: own, top: own, bottom: own));
  }

  void noteEndLeft(int last) {
    if (!controller.onlyEndShown || last + 1 >= pages.length) return;
    final after = pages[last + 1];
    if (!after.isTransitionPage && after.chapter?.id == chapter.id) {
      controller.onlyEndShown = false;
    }
  }

  void dispose() {
    shownIndex.dispose();
    mode.dispose();
  }
}
