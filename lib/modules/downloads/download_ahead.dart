import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/downloads/providers/download_queue.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/download_manager/next_downloads.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

Future<void> downloadAhead(WidgetRef ref, Chapter chapter) => downloadAheadIn(
  ProviderScope.containerOf(ref.context, listen: false),
  chapter,
);

Future<void> downloadAheadIn(
  ProviderContainer container,
  Chapter chapter,
) async {
  final manga = chapter.manga.value;
  if (manga == null ||
      manga.favorite != true ||
      (manga.isLocalArchive ?? false)) {
    return;
  }
  final settings = settingsRepository.current;
  final count =
      (manga.itemType == ItemType.anime
          ? settings.downloadAheadWhileWatching
          : settings.downloadAheadWhileReading) ??
      0;
  if (count <= 0) return;
  final chapters = selectDownloadAhead(
    manga.getChapterListForReading(toDownload: true),
    chapter,
    count: count,
    downloads: downloadRepository.getAll(),
  );
  if (chapters.isEmpty) return;
  await downloadRepository.enqueueAll(chapters, byItself: true);
  restartQueue(container);
}
