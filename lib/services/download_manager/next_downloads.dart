import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';

List<Chapter> selectNextDownloads(
  List<Chapter> chapters, {
  required int count,
  required Iterable<Download> downloads,
}) {
  if (count <= 0) return [];
  final unavailable = downloads
      .where(
        (download) =>
            download.isDownload == true || download.isStartDownload == true,
      )
      .map((download) => download.id)
      .toSet();
  return chapters
      .where(
        (chapter) =>
            chapter.isRead != true &&
            chapter.locked == null &&
            !unavailable.contains(chapter.id),
      )
      .take(count)
      .toList();
}

List<Chapter> selectNextDownloadsFrom(
  List<Chapter> readingOrder,
  Chapter? opening, {
  required int count,
  required Iterable<Download> downloads,
}) {
  final at = readingOrder.indexWhere((c) => c.id == opening?.id);
  final from = readingOrder.sublist(at < 0 ? 0 : at);
  return selectNextDownloads(
    from.any((c) => c.isRead != true) ? from : readingOrder,
    count: count,
    downloads: downloads.where(
      (d) => d.isDownload == true || d.byItself != true,
    ),
  );
}

List<Chapter> selectDownloadAhead(
  List<Chapter> readingOrder,
  Chapter current, {
  required int count,
  required Iterable<Download> downloads,
}) {
  if (count <= 0) return [];
  final currentDownloaded = downloads.any(
    (download) => download.id == current.id && download.isDownload == true,
  );
  if (!currentDownloaded) return [];
  final index = readingOrder.indexWhere((c) => c.id == current.id);
  if (index < 0) return [];
  final paused = {
    for (final download in downloads)
      if (download.paused ?? false) download.id,
  };
  return selectNextDownloads(
    readingOrder
        .skip(index + 1)
        .where((chapter) => chapter.isRead != true)
        .take(count)
        .where((chapter) => !paused.contains(chapter.id))
        .toList(),
    count: count,
    downloads: downloads,
  );
}
