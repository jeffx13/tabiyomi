import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/history_filters.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/history/history_entry.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';

const historyPageSize = 100;

typedef HistoryLine = ({History history, Chapter chapter, Manga manga});

typedef HistoryFeed = ({List<HistoryLine> lines, bool more, bool any});

HistoryFeed readHistory(
  List<ItemType> kinds, {
  String search = '',
  HistoryFilters filters = const HistoryFilters(),
  int count = historyPageSize,
  Set<int> without = const {},
}) {
  final lines = <HistoryLine>[];
  var any = false;
  var offset = 0;
  var size = historyPageSize;
  while (true) {
    final rows = historyRepository.page(
      kinds,
      search: search,
      offset: offset,
      limit: size,
    );
    offset += rows.length;
    final chapters = {
      for (final c in chapterRepository.getAllByIds([
        for (final e in rows) ?e.chapterId,
      ]).nonNulls)
        c.id!: c,
    };
    final mangas = {
      for (final m in mangaRepository.getAllByIds([
        for (final c in chapters.values) ?c.mangaId,
      ]).nonNulls)
        m.id!: m,
    };
    for (final row in rows) {
      final chapter = chapters[row.chapterId];
      final manga = mangas[chapter?.mangaId];
      if (chapter == null || manga == null) continue;
      if (!kinds.contains(manga.itemType)) continue;
      any = true;
      if (without.contains(row.id) || !filters.keeps(manga, chapter)) continue;
      if (lines.length == count) return (lines: lines, more: true, any: true);
      lines.add((history: row, chapter: chapter, manga: manga));
    }
    if (rows.length < size) return (lines: lines, more: false, any: any);
    size *= 2;
  }
}

Set<String> historySources(List<ItemType> kinds) => {
  for (final kind in kinds)
    for (final manga
        in mangaRepository
            .getAllByIds(historyRepository.mangaIdsByItemType(kind).toList())
            .nonNulls)
      if (manga.source?.isNotEmpty ?? false) manga.source!,
};
