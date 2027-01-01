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
    for (final line in _linesOf(rows)) {
      final (:history, :chapter, :manga) = line;
      if (!kinds.contains(manga.itemType)) continue;
      any = true;
      if (without.contains(history.id) || !filters.keeps(manga, chapter)) {
        continue;
      }
      if (lines.length == count) return (lines: lines, more: true, any: true);
      lines.add(line);
    }
    if (rows.length < size) return (lines: lines, more: false, any: any);
    size *= 2;
  }
}

List<HistoryLine> historyLines(Iterable<int> ids) =>
    _linesOf(historyRepository.getAllByIds(ids));

List<HistoryLine> _linesOf(List<History> rows) {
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
  return [
    for (final row in rows)
      if (chapters[row.chapterId] case final chapter?)
        if (mangas[chapter.mangaId] case final manga?)
          (history: row, chapter: chapter, manga: manga),
  ];
}

Set<String> historySources(List<ItemType> kinds) => {
  for (final kind in kinds)
    for (final manga
        in mangaRepository
            .getAllByIds(historyRepository.mangaIdsByItemType(kind).toList())
            .nonNulls)
      if (manga.source?.isNotEmpty ?? false) manga.source!,
};
