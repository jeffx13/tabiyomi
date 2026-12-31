import 'package:collection/collection.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/repositories/download_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/reader/locked_chapters.dart';
import 'package:mangayomi/services/same_chapter.dart';
import 'package:mangayomi/utils/utils.dart' show getSource;

Manga? pickedTitleFor(Chapter episode) {
  final manga = episode.manga.value;
  final other = SeriesPicks.of(episode.mangaId).elsewhere;
  if (manga == null || other == null || other == manga.id) return null;
  final title = mangaRepository.findById(other);
  if (title == null ||
      downloadRepository.getByChapterId(episode.id)?.isDownload == true) {
    return null;
  }
  final source = getSource(
    title.lang ?? '',
    title.source ?? '',
    title.sourceId,
    installedOnly: true,
  );
  return source == null ? null : title;
}

Chapter? copyIn(Manga title, Chapter episode) {
  final copies = Listing.of(title)
      .same(episode, Listing.of(episode.manga.value!));
  if (copies.isEmpty) return null;
  return copies.firstWhereOrNull((c) => lockOf(c) == null) ?? episode;
}
