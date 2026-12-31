import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chapter_downloads_provider.g.dart';

@riverpod
Stream<Set<int>> downloadedChapterIds(Ref ref) {
  return downloadRepository.watchDownloaded().map(
    (list) => list.map((d) => d.id).whereType<int>().toSet(),
  );
}

@riverpod
Stream<Map<int, Download>> pendingDownloads(Ref ref) {
  return downloadRepository.watchPending().map(
    (list) => {
      for (final d in list)
        if (d.id != null) d.id!: d,
    },
  );
}
