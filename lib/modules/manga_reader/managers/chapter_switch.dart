import 'dart:async';

import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/downloads/download_ahead.dart';
import 'package:mangayomi/modules/manga_reader/managers/place_keeper.dart';
import 'package:mangayomi/modules/manga_reader/managers/reader_position.dart';
import 'package:mangayomi/modules/manga_reader/providers/manga_reader_provider.dart';
import 'package:mangayomi/modules/manga_reader/providers/reader_controller_provider.dart';
import 'package:mangayomi/modules/reader_common/missing_chapters_warning.dart';
import 'package:mangayomi/modules/reader_common/reader_chapter_navigation.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/get_chapter_pages.dart';
import 'package:mangayomi/services/reader/u_chap_data_preload.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

class ReaderChapterSwitch {
  ReaderChapterSwitch(this.at, this.place);

  final ReaderPosition at;
  final PlaceKeeper place;

  bool get isLocal => at.chapter.manga.value!.isLocalArchive ?? false;

  late var beside = at.controller.readNeighbours();

  late bool isBookmarked = at.controller.getChapterBookmarked();

  void look() {
    isBookmarked = at.controller.getChapterBookmarked();
    beside = at.controller.readNeighbours();
  }

  void toggleBookmark() => isBookmarked = at.controller.toggleBookmark();

  bool follow({required int number}) {
    final page = at.page!;
    if (page.isTransitionPage) return false;
    final next = page.chapter!;
    if (at.controller.chapter.id == next.id) return false;

    final previous = at.controller;
    int placeOf(int? chapterId) =>
        at.pages.indexWhere((page) => page.chapter?.id == chapterId);
    final over = placeOf(previous.chapter.id) < placeOf(next.id);
    final pageUrls = at.urlModel.pageUrls;
    previous.endPeek(pageUrls);
    previous.setPageIndex(
      over ? previous.getCachedPageLength(pageUrls) - 1 : number,
      true,
      pageUrls,
      whole: over || at.showsWholePages,
    );
    at.controller = at.ref.read(
      readerControllerProvider(chapter: next).notifier,
    );
    at.chapter = next;
    at.urlModel = page.chapterUrlModel ?? at.urlModel;
    look();
    place.writeHistory();
    downloadAhead(at.ref, next);
    // The reader closes only the last controller, release each one here
    previous.keepAliveLink?.close();
    return true;
  }

  List<StreamSubscription<void>> _watches = const [];
  late (int, int?) _count;

  void watch(void Function() changed) {
    final id = at.controller.getManga().id!;
    _count = chapterRepository.sizeOf(id);
    _watches = [
      chapterRepository.watchNamesByMangaId(id).listen((_) {
        final now = chapterRepository.sizeOf(id);
        if (!at.context.mounted || now == _count) return;
        _count = now;
        at.controller.getManga().chapters.loadSync();
        changed();
      }),
      downloadRepository.watchDownloadedChanges().listen((_) {
        if (!at.context.mounted || !at.controller.getManga().goesByDownloads) {
          return;
        }
        final now = at.controller.readNeighbours();
        if (now.next?.id != beside.next?.id ||
            now.previous?.id != beside.previous?.id) {
          changed();
        }
      }),
    ];
  }

  Future<void> open({required bool next}) async {
    final controller = at.controller;
    final around = controller.readNeighbours();
    final chapter = next ? around.next : around.previous;
    if (chapter == null) return;
    if (next &&
        !await confirmSkippingMissingChapters(
          at.context,
          controller,
          chapter,
        )) {
      return;
    }
    if (at.context.mounted) _replaceWith(chapter);
  }

  bool _turnedBack = false;

  void turnBack() {
    if (_turnedBack || beside.previous == null) return;
    _turnedBack = true;
    ReaderChapterNavigation.openInstantly(at: 1);
    unawaited(open(next: false));
  }

  Future<void> refresh([Chapter? target]) async {
    final chapter = target ?? at.chapter;
    place.savePage();
    // Save first, the rebuilt reader reads the list
    await ChapterCache().expire(chapter);
    if (!at.context.mounted) return;
    at.ref.invalidate(getChapterPagesProvider(chapter: chapter));
    if (chapter.id case final id?) at.ref.invalidate(mangaReaderProvider(id));
    final same = chapter.id == at.chapter.id;
    final atEnd = same && at.controller.onlyEndShown;
    if (same && !atEnd && !at.controller.visiting) {
      ReaderChapterNavigation.openAgainAt(place.here);
    }
    _replaceWith(chapter, atEnd: atEnd);
  }

  Future<void> reload(
    UChapDataPreload page,
    Future<bool> Function(UChapDataPreload) recover,
  ) async {
    if (await recover(page) || !at.context.mounted) return;
    await refresh(page.chapter);
  }

  void _replaceWith(Chapter chapter, {bool atEnd = false}) {
    ReaderChapterNavigation.markNavigatingToChapter();
    if (atEnd) ReaderChapterNavigation.openInstantly(at: 1);
    try {
      pushReplacementMangaReaderView(context: at.context, chapter: chapter);
    } catch (_) {
      // dispose() won't run to reset the flag after an error
      ReaderChapterNavigation.reset();
      rethrow;
    }
  }

  void dispose() {
    for (final watch in _watches) {
      unawaited(watch.cancel());
    }
  }
}
