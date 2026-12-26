import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/services/episode_match.dart';
import 'package:mangayomi/services/local_books/audio_title.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

String nameOfChapter(Chapter chapter, Manga? manga, AppLocalizations l10n) {
  final name = chapter.name ?? '';
  if (manga == null || (manga.isLocalArchive ?? false)) return name;
  final number = double.tryParse(name);
  if (number != null &&
      number >= 0 &&
      number < ChapterRecognition.largestChapterNumber) {
    return numberedChapter(manga, number, l10n);
  }
  final title = manga.name ?? '';
  final film =
      manga.itemType == ItemType.anime &&
      isBareEpisodeName(title, name) &&
      ChapterRecognition().rawSeasonAndNumber(title, name).$2 == null &&
      chapterRepository.countedIdsOf(manga.id).length == 1;
  return film ? title : name;
}

String countOfChapters(AppLocalizations l10n, ItemType kind, int count) =>
    kind == ItemType.anime ? l10n.n_episodes(count) : l10n.n_chapters(count);

String numberedChapter(Manga manga, double number, AppLocalizations l10n) {
  final whole = number.toInt();
  final words = isAudioTitle(manga)
      ? l10n.book_chapter_numbered(whole)
      : manga.itemType == ItemType.anime
      ? l10n.watch_order_episode(whole)
      : l10n.chapter_numbered(whole);
  return number == whole ? words : words.replaceFirst('$whole', '$number');
}
