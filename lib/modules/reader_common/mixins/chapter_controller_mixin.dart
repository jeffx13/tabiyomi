import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/reader/locked_chapters.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

mixin ChapterControllerMixin {
  Chapter get chapter;

  Manga getManga() => chapter.manga.value!;

  bool get incognitoMode => settingsRepository.current.incognitoMode!;

  Settings getIsarSetting() => settingsRepository.current;

  String getMangaName() => getManga().name!;
  String getChapterTitle() => chapter.name!;

  ({Chapter? previous, Chapter? next}) readNeighbours() =>
      neighboursIn(getManga(), chapter);

  static ({Chapter? previous, Chapter? next}) neighboursIn(
    Manga manga,
    Chapter chapter,
  ) {
    bool here(Chapter c) => c.id == chapter.id;
    var list = manga.getChapterListForReading(current: chapter);
    var i = list.indexWhere(here);
    if (i < 0) {
      list = manga.chapters.toList();
      i = list.indexWhere(here);
    }
    return (
      previous: i > 0 ? _open(list[i - 1]) : null,
      next: i < 0 ? null : _open(list.elementAtOrNull(i + 1)),
    );
  }

  static Chapter? _open(Chapter? chapter) =>
      chapter == null || lockOf(chapter) != null ? null : chapter;

  Chapter? chapterAfter(Chapter from) => neighboursIn(getManga(), from).next;

  bool get listens => false;

  (Manga, Chapter) counted(Chapter chapter) => (getManga(), chapter);

  /// A glance only adds time, a new date beats other devices
  Future<void> setHistoryUpdate({
    int elapsedSeconds = 0,
    Chapter? of,
    bool glance = false,
    int characters = 0,
    int words = 0,
  }) async {
    if (incognitoMode) return;
    // Read now, the provider may be disposed before the history is written
    final (manga, chapter) = counted(of ?? this.chapter);
    final url = manga.itemType == ItemType.anime ? chapter.url : null;
    if (elapsedSeconds > 0) {
      unawaited(
        readingDayRepository.add(
          manga,
          seconds: elapsedSeconds,
          characters: characters,
          words: words,
          episode: url,
          audio: listens && manga.itemType != ItemType.anime,
        ),
      );
    }
    if (glance) {
      return historyRepository.addTime(manga.id!, elapsedSeconds);
    }
    // The last save may outlive the provider
    final release = chapterRepository.retainForReading(chapter);
    try {
      await historyRepository.readNow(manga, chapter, seconds: elapsedSeconds);
    } finally {
      release();
    }
  }
}

// Don't overwrite a newer place from another device with this one
class LeftPlace {
  ({int mangaId, int chapterId, Object here, String stored})? _left;

  (int?, Object)? _read;

  bool glanced(Chapter chapter, Object here, int seconds) {
    final before = _read;
    _read = (chapter.id, here);
    return before == _read && seconds < 30;
  }

  Future<void> saved(
    Chapter chapter,
    Object here, {
    Future<void>? written,
  }) async {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) return;
    final mangaId = chapter.mangaId, chapterId = chapter.id;
    if (mangaId == null || chapterId == null) return;
    await written;
    await dbWriteQueue.run(() {});
    _left = (
      mangaId: mangaId,
      chapterId: chapterId,
      here: here,
      stored: _stored(mangaId, chapterId),
    );
  }

  bool overtaken(Chapter chapter, Object here) {
    final left = _left;
    if (left == null) return false;
    if (left.chapterId != chapter.id || left.here != here) {
      _left = null;
      return false;
    }
    return _stored(left.mangaId, left.chapterId) != left.stored;
  }

  static String _stored(int mangaId, int chapterId) {
    final history = historyRepository.findFirstByMangaId(mangaId);
    final chapter = chapterRepository.findByIdSync(chapterId);
    return '${history?.chapterId} ${history?.date} '
        '${chapter?.updatedAt} ${chapter?.lastPageRead} ${chapter?.isRead}';
  }
}
