import 'package:collection/collection.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/reader/locked_chapters.dart';
import 'package:mangayomi/utils/chapter_gaps.dart';
import 'package:mangayomi/utils/chapter_order.dart';
import 'package:mangayomi/utils/frame_gaps.dart';

List<Chapter> newChaptersToDownload(
  String mangaTitle,
  List<Chapter> all,
  Set<int?> newIds, {
  Iterable<String> hiddenScanlators = const [],
  bool skipDuplicates = true,
}) {
  return [
    for (final c in _shown(mangaTitle, all, hiddenScanlators, skipDuplicates))
      if (newIds.contains(c.id) && c.isRead != true) c,
  ];
}

List<Chapter> _shown(
  String mangaTitle,
  List<Chapter> all,
  Iterable<String> hidden,
  bool skipDuplicates,
) {
  final visible = [
    for (final c in all)
      if (!hidden.contains(c.scanlator)) c,
  ];
  return skipDuplicates
      ? ChapterOrder(mangaTitle, visible).withoutCopies(visible)
      : visible;
}

List<Update> listedUpdates(Iterable<Update> updates) =>
    updates.where(_listing()).toList();

Future<List<Update>> listedUpdatesInPassing(Iterable<Update> updates) async {
  final isListed = _listing();
  final listed = <Update>[];
  final gaps = FrameGaps();
  for (final update in updates) {
    if (isListed(update)) listed.add(update);
    await gaps.leave();
  }
  return listed;
}

bool Function(Update update) _listing() {
  final settings = settingsRepository.current;
  final leftOut = <int, Set<int>>{};
  return (update) {
    final mangaId = update.mangaId;
    if (mangaId == null) return true;
    final out = leftOut[mangaId] ??= _leftOut(mangaId, settings);
    if (out.isEmpty) return true;
    update.chapter.loadSync();
    return !out.contains(update.chapter.value?.id);
  };
}

final _leftOutBefore = <int, (String, Set<int>)>{};

Set<int> _leftOut(int mangaId, Settings settings) {
  final hidden = settings.hiddenGroupsOf(mangaId);
  final skip = settings.skipDuplicateChapters ?? true;
  if (!skip && hidden.isEmpty) return const {};
  final manga = mangaRepository.findById(mangaId);
  final state =
      '$skip $hidden ${manga?.lastUpdate} ${chapterRepository.sizeOf(mangaId)}';
  final before = _leftOutBefore[mangaId];
  if (before != null && before.$1 == state) return before.$2;
  final all = [...chapterRepository.getAllByMangaId(mangaId)]
    ..sort((a, b) => a.id!.compareTo(b.id!));
  final out = {for (final c in all) c.id!}
    ..removeAll([
      for (final c in _shown(manga?.name ?? '', all, hidden, skip)) c.id,
    ]);
  _leftOutBefore[mangaId] = (state, out);
  return out;
}

SortChapter? storedChapterSortDefault(Settings settings, ItemType itemType) =>
    switch (itemType) {
      ItemType.manga => settings.defaultMangaChapterSort,
      ItemType.novel => settings.defaultNovelChapterSort,
      ItemType.anime => settings.defaultAnimeChapterSort,
    };

void storeChapterSortDefault(
  Settings settings,
  ItemType itemType,
  SortChapter? sort,
) => switch (itemType) {
  ItemType.manga => settings.defaultMangaChapterSort = sort,
  ItemType.novel => settings.defaultNovelChapterSort = sort,
  ItemType.anime => settings.defaultAnimeChapterSort = sort,
};

SortChapter defaultChapterSort(Settings settings, ItemType itemType) =>
    storedChapterSortDefault(settings, itemType) ?? SortChapter(reverse: true);

SortChapter chapterSortOf(Settings settings, int? mangaId, ItemType itemType) {
  final own = settings.sortChapterList
      ?.where((e) => e.mangaId == mangaId)
      .firstOrNull;
  final chosen =
      own != null &&
      (own.chosen == true || own.index != 1 || own.reverse != false);
  return chosen ? own : defaultChapterSort(settings, itemType);
}

extension MangaExtensions on Manga {
  bool get neverLoaded => !(isLocalArchive ?? false) && (lastUpdate ?? 0) <= 0;

  int unreadChaptersCount(Settings settings) => id == null
      ? 0
      : chapterRepository.unreadOf(id!, without: settings.hiddenGroupsOf(id));

  ({int all, int read}) chaptersRead(Settings settings) {
    final hidden = settings.hiddenGroupsOf(id);
    final all = chapterRepository.countedByMangaId(id, without: hidden);
    return (all: all, read: all - unreadChaptersCount(settings));
  }

  double shareRead(Settings settings) {
    final (:all, :read) = chaptersRead(settings);
    return all == 0 ? 0 : read / all;
  }

  ChapterOrder get _order => ChapterOrder(name ?? '', chapters);

  List<Chapter> chaptersInOrder() => _order.chapters;

  List<Chapter> onDevice(Iterable<Chapter> chapters) =>
      _onDevice([...chapters], settingsRepository.current);

  List<Chapter> _onDevice(List<Chapter> chapters, Settings settings) {
    if (chapters.isEmpty || !_onlyDownloaded(settings)) return chapters;
    final ids = downloadRepository.getDownloadedIdsAmong([
      for (final c in chapters) ?c.id,
    ]);
    return [
      for (final c in chapters)
        if (ids.contains(c.id)) c,
    ];
  }

  bool _onlyDownloaded(Settings settings) =>
      (settings.downloadedOnlyMode ?? false) && !(isLocalArchive ?? false);

  bool get goesByDownloads {
    final settings = settingsRepository.current;
    return _onlyDownloaded(settings) ||
        (settings.chapterFilterDownloadedList ?? const []).any(
          (e) => e.mangaId == id && e.type != 0,
        );
  }

  bool holdsBackAfter(Chapter last) {
    if (!_onlyDownloaded(settingsRepository.current)) return false;
    final list = getChapterListForReading(current: last, toDownload: true);
    final at = list.indexWhere((c) => c.id == last.id);
    return at >= 0 && at + 1 < list.length;
  }

  Chapter? lockedAfter(Chapter last) {
    final list = getChapterListForReading(current: last);
    final at = list.indexWhere((c) => c.id == last.id);
    final next = at < 0 ? null : list.elementAtOrNull(at + 1);
    return next != null && lockOf(next) != null ? next : null;
  }

  List<Chapter> getFilteredChapters({bool toDownload = false}) => _filtered(
    chaptersInOrder(),
    settingsRepository.current,
    toDownload: toDownload,
  );

  List<Chapter> _filtered(
    List<Chapter> data,
    Settings settings, {
    bool toDownload = false,
  }) {
    final filterUnread =
        ((settings.chapterFilterUnreadList ?? const [])
                    .where((e) => e.mangaId == id)
                    .firstOrNull ??
                ChapterFilterUnread(mangaId: id, type: 0))
            .type!;

    final filterBookmarked =
        ((settings.chapterFilterBookmarkedList ?? const [])
                    .where((e) => e.mangaId == id)
                    .firstOrNull ??
                ChapterFilterBookmarked(mangaId: id, type: 0))
            .type!;

    final filterDownloaded = toDownload || _onlyDownloaded(settings)
        ? 0
        : ((settings.chapterFilterDownloadedList ?? const [])
                      .where((e) => e.mangaId == id)
                      .firstOrNull ??
                  ChapterFilterDownloaded(mangaId: id, type: 0))
              .type!;

    final filterScanlator = settings.hiddenGroupsOf(id);

    final chapterIds = data.map((c) => c.id).whereType<int>().toList();
    final downloadedIds = (filterDownloaded == 0 || chapterIds.isEmpty)
        ? const <int>{}
        : downloadRepository.getDownloadedIdsAmong(chapterIds);

    return (toDownload ? data : _onDevice(data, settings))
        .where(
          (e) => filterUnread == 1
              ? e.isRead == false
              : filterUnread == 2
              ? e.isRead == true
              : true,
        )
        .where(
          (e) => filterBookmarked == 1
              ? e.isBookmarked == true
              : filterBookmarked == 2
              ? e.isBookmarked == false
              : true,
        )
        .where((e) {
          if (filterDownloaded == 0) return true;
          final dl = downloadedIds.contains(e.id);
          return filterDownloaded == 1 ? dl : !dl;
        })
        .where((e) => !filterScanlator.contains(e.scanlator))
        .toList();
  }

  List<Chapter> _keeping(
    Chapter? current,
    List<Chapter> list,
    ChapterOrder order,
  ) {
    if (current == null || list.any((c) => c.id == current.id)) return list;
    final ids = {for (final c in list) c.id, current.id};
    return [
      for (final c in order.chapters)
        if (ids.contains(c.id)) c,
    ];
  }

  List<Chapter> getSortedFilteredChapters({Chapter? current}) {
    final settings = settingsRepository.current;
    final sort = chapterSortOf(settings, id, itemType);

    final order = _order;
    final list = _keeping(current, _filtered(order.chapters, settings), order);
    var by =
        ChapterSortBy.values.elementAtOrNull(sort.index!) ??
        ChapterSortBy.order;
    if (!chapterSortApplies(by, name ?? '', order.chapters)) {
      by = ChapterSortBy.order;
    }
    int date(Chapter c) => int.tryParse(c.dateUpload ?? '') ?? 0;
    final compare = switch (by) {
      ChapterSortBy.order => null,
      ChapterSortBy.group => (
        Chapter a,
        Chapter b,
      ) => (a.scanlator ?? '').compareTo(b.scanlator ?? ''),
      ChapterSortBy.date => (Chapter a, Chapter b) => date(
        a,
      ).compareTo(date(b)),
      ChapterSortBy.name => (Chapter a, Chapter b) => compareNatural(
        a.name ?? '',
        b.name ?? '',
      ),
    };
    if (compare != null) mergeSort(list, compare: compare);

    return sort.reverse! ? list : list.reversed.toList();
  }

  List<Chapter> copiesOf(Iterable<Chapter> of) {
    final order = _order;
    final ids = {for (final c in of) c.id};
    final byNumber = groupBy(of, order.numberOf);
    return [
      for (final c in order.chapters)
        if (!ids.contains(c.id) &&
            (byNumber[order.numberOf(c)]?.any((o) => order.areCopies(o, c)) ??
                false))
          c,
    ];
  }

  List<Chapter> copiesToMark(Iterable<Chapter> of, {required bool read}) {
    if (itemType == ItemType.anime ||
        !(settingsRepository.current.markCopiesRead ?? true)) {
      return const [];
    }
    final ids = [for (final c in copiesOf(of)) c.id!];
    // Read again, saving a stale list would overwrite a later bookmark
    return [
      for (final c in chapterRepository.getAllByIds(ids).nonNulls)
        if ((c.isRead ?? false) != read) c,
    ];
  }

  List<Chapter> getChapterListForReading({
    Chapter? current,
    bool followSkipSettings = true,
    bool toDownload = false,
  }) {
    final settings = settingsRepository.current;
    final order = _order;
    final chosen =
        (!followSkipSettings || (settings.skipFilteredChapters ?? true))
        ? _filtered(order.chapters, settings, toDownload: toDownload)
        : toDownload
        ? order.chapters
        : _onDevice(order.chapters, settings);
    var list = _keeping(current, withoutTrailers(chosen), order);
    if (current != null && (settings.skipReadChapters ?? false)) {
      list = [
        for (final c in list)
          if (c.isRead != true || c.id == current.id) c,
      ];
    }
    if (followSkipSettings && !(settings.skipDuplicateChapters ?? true)) {
      return list;
    }
    return order.withoutCopies(list, current: current);
  }

  List<Chapter> wholeReadingOrder({required Chapter current}) =>
      _order.withoutCopies(withoutTrailers(_order.chapters), current: current);

  List<ChapterNumberRange> missingChapterRanges() => _ownBook
      ? const []
      : missingChapterNumberRanges(name ?? '', withoutTrailers(chapters));

  Map<int, List<ChapterNumberRange>> missingBetween(List<Chapter> listed) =>
      _ownBook
      ? const {}
      : gapsBetweenRows(
          name ?? '',
          withoutTrailers(listed),
          withoutTrailers(chapters),
        );

  bool get _ownBook => itemType == ItemType.novel && (isLocalArchive ?? false);
}

extension HiddenGroups on Settings {
  List<String> hiddenGroupsOf(int? mangaId) => [
    for (final filter in filterScanlatorList ?? const <FilterScanlator>[])
      if (filter.mangaId == mangaId) ...?filter.scanlators,
  ];
}

List<Chapter> withoutTrailers(Iterable<Chapter> chapters) => [
  for (final c in chapters)
    if (!(c.isTrailer ?? false)) c,
];
