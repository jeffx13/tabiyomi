import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';

bool isPastStart(ItemType kind, String? saved) {
  final value = double.tryParse(saved ?? '') ?? 0;
  return switch (kind) {
    ItemType.manga => value > 1,
    ItemType.anime => value >= 1000,
    ItemType.novel => value > 0 && value < 1,
  };
}

double? shareDone(ItemType kind, Chapter chapter) {
  final saved = chapter.lastPageRead;
  if (!isPastStart(kind, saved)) return null;
  final at = double.parse(saved!);
  final all = switch (kind) {
    ItemType.manga => chapter.pageCount?.toDouble(),
    ItemType.anime => double.tryParse(chapter.duration ?? ''),
    ItemType.novel => 1.0,
  };
  return all == null || all < at ? null : at / all;
}

bool isFinished(ItemType kind, Chapter chapter) =>
    (chapter.isRead ?? false) && !isPastStart(kind, chapter.lastPageRead);

bool reachedChapterEnd(int pageIndex, int pageLength) =>
    pageLength > 0 && pageIndex >= pageLength - 1;

int resumePageIndex(String? lastPageRead) =>
    ((int.tryParse(lastPageRead ?? '') ?? 1) - 1).clamp(0, 1 << 30);
