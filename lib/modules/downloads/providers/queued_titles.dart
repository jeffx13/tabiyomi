import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/providers/chapter_downloads_provider.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/download_manager/download_queue_order.dart';
import 'package:mangayomi/utils/chapter_order.dart';

typedef QueuedChapter = ({Download record, Chapter chapter});

class QueuedTitle {
  const QueuedTitle(this.manga, this.downloads);

  final Manga manga;
  final List<QueuedChapter> downloads;

  Iterable<int> get ids => downloads.map((download) => download.record.id!);

  List<QueuedChapter> get asListed {
    final states = statesOf(downloads);
    return [for (final state in DownloadState.values) ...?states[state]];
  }
}

Map<DownloadState, List<QueuedChapter>> statesOf(
  Iterable<QueuedChapter> downloads,
) => groupBy(downloads, (download) => downloadStateOf(download.record));

final queueCountProvider = Provider.autoDispose<({int left, int failed})>((
  ref,
) {
  final records = ref.watch(pendingDownloadsProvider).value?.values ?? const [];
  final failed = records.where(hasFailed).length;
  return (left: records.length - failed, failed: failed);
});

final queuedTitlesProvider =
    NotifierProvider.autoDispose<QueuedTitles, List<QueuedTitle>?>(
      QueuedTitles.new,
    );

class QueuedTitles extends Notifier<List<QueuedTitle>?> {
  final _chapters = <int, Chapter>{};
  final _titles = <int, Manga>{};

  @override
  List<QueuedTitle>? build() {
    DownloadQueueOrder.changes.addListener(ref.invalidateSelf);
    ref.onDispose(
      () => DownloadQueueOrder.changes.removeListener(ref.invalidateSelf),
    );
    final pending = ref.watch(pendingDownloadsProvider).value;
    if (pending == null) return null;
    _read(pending.keys);
    final byTitle = <int, List<QueuedChapter>>{};
    final orphans = <int>[];
    for (final record in DownloadQueueOrder.sorted([...pending.values])) {
      final chapter = _chapters[record.id];
      if (chapter == null || !_titles.containsKey(chapter.mangaId)) {
        orphans.add(record.id!);
        continue;
      }
      (byTitle[chapter.mangaId!] ??= []).add((
        record: record,
        chapter: chapter,
      ));
    }
    if (orphans.isNotEmpty) downloadRepository.deleteAll(orphans);
    return [
      for (final MapEntry(:key, :value) in byTitle.entries)
        QueuedTitle(_titles[key]!, value),
    ];
  }

  void _read(Iterable<int> ids) {
    final chapters = chapterRepository
        .getAllByIds([...ids.where((id) => !_chapters.containsKey(id))])
        .nonNulls
        .toList();
    final titles = {for (final chapter in chapters) ?chapter.mangaId}
        .where((id) => !_titles.containsKey(id));
    for (final manga in mangaRepository.getAllByIds([...titles]).nonNulls) {
      _titles[manga.id!] = manga;
    }
    for (final chapter in chapters) {
      _chapters[chapter.id!] = chapter..manga.value = _titles[chapter.mangaId];
    }
  }
}

List<int> inChapterOrder(QueuedTitle title) => [
  for (final chapter in ChapterOrder(title.manga.name ?? '', [
    for (final download in title.downloads) download.chapter,
  ]).chapters)
    chapter.id!,
];
