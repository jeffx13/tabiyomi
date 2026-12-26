import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/modules/manga_reader/utils/reading_kind.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_reader_settings_mixin.dart';
import 'package:mangayomi/modules/reader_common/mixins/chapter_controller_mixin.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/extensions/chapter_extensions.dart';
import 'package:mangayomi/services/download_manager/delete_after_reading.dart';
import 'package:mangayomi/services/reader/chapter_progress.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'reader_controller_provider.g.dart';

@riverpod
class CurrentIndex extends _$CurrentIndex {
  @override
  int build(Chapter chapter) {
    final incognitoMode = ref.watch(incognitoModeStateProvider);
    if (incognitoMode) return 0;
    return ref
        .read(readerControllerProvider(chapter: chapter).notifier)
        .getPageIndex();
  }

  void setCurrentIndex(int currentIndex) {
    state = currentIndex;
  }
}

BoxFit getBoxFit(ScaleType scaleType) {
  return switch (scaleType) {
    ScaleType.fitHeight => BoxFit.fitHeight,
    ScaleType.fitWidth => BoxFit.fitWidth,
    ScaleType.fitScreen => BoxFit.contain,
    ScaleType.originalSize => BoxFit.cover,
    ScaleType.smartFit => BoxFit.contain,
    _ => BoxFit.cover,
  };
}

@riverpod
class ReaderController extends _$ReaderController
    with ChapterControllerMixin, ChapterReaderSettingsMixin {
  @override
  KeepAliveLink build({required Chapter chapter}) {
    _sessionChapter = chapterRepository.resolveForReading(chapter);
    ref.onDispose(chapterRepository.retainForReading(this.chapter));
    _keepAliveLink = ref.keepAlive();
    noteLongStrips(getIsarSetting().longStripTitles ?? const []);
    return _keepAliveLink!;
  }

  void noteLongStrip() {
    final id = getManga().id!;
    noteLongStrips([id]);
    if (incognitoMode) return;
    settingsRepository.update(
      (s) => s.longStripTitles = [...?s.longStripTitles, id],
    );
    onSettingsMutated();
  }

  Chapter? _sessionChapter;
  @override
  Chapter get chapter => _sessionChapter ?? super.chapter;

  KeepAliveLink? _keepAliveLink;
  KeepAliveLink? get keepAliveLink => _keepAliveLink;

  @override
  final bool incognitoMode = settingsRepository.current.incognitoMode!;

  ReaderMode getReaderMode() {
    final personalReaderModeList =
        getIsarSetting().personalReaderModeList ?? [];
    final personalReaderMode = personalReaderModeList.where(
      (element) => element.mangaId == getManga().id,
    );
    if (personalReaderMode.isNotEmpty) {
      return personalReaderMode.first.readerMode;
    }
    return defaultReaderMode;
  }

  ReaderMode get defaultReaderMode => ref.read(
    isLongStrip(getManga())
        ? stripReadingModeStateProvider
        : defaultReadingModeStateProvider,
  );

  void setReaderMode(ReaderMode? newReaderMode) {
    List<PersonalReaderMode>? personalReaderModeLists = [];
    for (var personalReaderMode
        in getIsarSetting().personalReaderModeList ?? []) {
      if (personalReaderMode.mangaId != getManga().id) {
        personalReaderModeLists.add(personalReaderMode);
      }
    }
    if (newReaderMode != null) {
      personalReaderModeLists.add(
        PersonalReaderMode()
          ..mangaId = getManga().id
          ..readerMode = newReaderMode,
      );
    }
    settingsRepository.update(
      (s) => s.personalReaderModeList = personalReaderModeLists,
    );
    onSettingsMutated();
  }

  int? _cachedPageLength;
  int getCachedPageLength([List fallback = const []]) {
    return _cachedPageLength ??= fallback.length;
  }

  int getPageIndex() =>
      incognitoMode ? 0 : resumePageIndex(chapter.lastPageRead);

  static final _finished = <int>{};
  static void forgetFinished() => _finished.clear();

  bool _viewingFinished = false;
  bool get _keepsStart =>
      _viewingFinished ||
      (_finished.contains(chapter.id) && (chapter.isRead ?? false));

  bool onlyEndShown = false;

  bool visiting = false;

  void saveSpot(int page, double spot) {
    if (_keepsStart || onlyEndShown || visiting || incognitoMode) return;
    unawaited(
      chapterRepository.saveSpot(
        chapter.id!,
        spot,
        onPage: (read) => resumePageIndex(read) == page,
      ),
    );
  }

  void setPageIndex(
    int newIndex,
    bool save,
    List pageUrls, {
    bool whole = true,
  }) {
    if (_keepsStart || onlyEndShown || visiting || incognitoMode) return;
    final pageLength = getCachedPageLength(pageUrls);
    if (pageLength == 0) return;
    final isRead = whole && reachedChapterEnd(newIndex, pageLength);
    if (isRead || save) {
      void executeSave() {
        if (_keepsStart || incognitoMode || !ref.mounted) return;
        _viewingFinished = isRead;
        if (isRead) _finished.add(chapter.id!);
        final wasRead = chapter.isRead ?? false;
        // Re-saving the same place would override another device's read
        if (resumePageIndex(chapter.lastPageRead) == newIndex &&
            (wasRead || !isRead)) {
          return;
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        final siblings = <Chapter>[
          if (isRead && !wasRead)
            ...?chapter.manga.value?.copiesToMark([chapter], read: true),
        ];
        for (final c in siblings) {
          c.isRead = true;
          c.lastPageRead = '1';
          c.updatedAt = now;
        }
        final chap = chapter;
        chapterRepository.writeTransaction(() {
          chap.isRead = wasRead || isRead;
          chap.lastPageRead = isRead ? '1' : (newIndex + 1).toString();
          chap.pageCount = pageLength;
          chap.updatedAt = now;
          chapterRepository.putProgressSync(chap);
          if (siblings.isNotEmpty) chapterRepository.putAllSync(siblings);
        });
        if (isRead && !wasRead) {
          chapter.updateTrackChapterRead(ref);
          // Delete later, the reader may still be showing this chapter
          queueDeleteAfterReading(chapter);
        }
      }

      if (save) {
        executeSave();
      } else {
        Future.microtask(executeSave);
      }
      return;
    }
  }
}
