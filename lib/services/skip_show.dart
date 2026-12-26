import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/skip_times.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/aniskip.dart';
import 'package:mangayomi/services/discovery/anilist_discovery.dart';
import 'package:mangayomi/services/discovery/show_search.dart';
import 'package:mangayomi/services/episode_match.dart';
import 'package:mangayomi/services/episode_query.dart';
import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/marked_times.dart';
import 'package:mangayomi/services/releases/airing_store.dart';
import 'package:mangayomi/services/show_info.dart';
import 'package:mangayomi/services/show_kind.dart';
import 'package:mangayomi/services/trackers/seasons.dart';
import 'package:mangayomi/models/listed_season.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';

final _looked = <Object, SkipShow?>{};

Future<SkipShow?> _showToAskAbout(
  Manga manga, {
  SkipShow? picked,
  SkipShow? found,
}) async {
  if (picked != null) return picked;
  final title = manga.name ?? '';
  final mal =
      trackRepository.getMediaIdBySyncAndManga(1, manga.id!) ??
      manga.idsOnTrackers[1];
  if (mal != null) return (malId: mal, title: title);
  final aniList =
      trackRepository.getMediaIdBySyncAndManga(2, manga.id!) ??
      manga.idsOnTrackers[2];
  if (aniList == null) {
    if (found != null) return found;
    final info = await showInfoStore.load(manga);
    if (info case ShowInfo(:final malId?, :final showTitle?)) {
      return (malId: malId, title: showTitle);
    }
  }
  final key = aniList ?? title;
  if (!_looked.containsKey(key)) {
    try {
      final media = aniList == null
          ? await findShow(title)
          : (await fetchMediaWithRelations(aniList)).$1;
      _looked[key] = switch (media?.idMal) {
        final malId? => (malId: malId, title: media!.title),
        null => null,
      };
    } catch (_) {
      if (found == null) rethrow;
      return found;
    }
  }
  final show = _looked[key];
  if (show != null) airingStore.keepFound(manga.id!, show);
  return show;
}

(SkipShow?, int?)? _seasonOf(Manga manga, Chapter episode, SkipShow? picked) {
  final seasons = TitleSeasons.of(manga);
  final number = seasons.through(episode);
  final place = number == null ? -1 : seasons.listed.placeOf(number);
  if (place < 0 ||
      number != number!.roundToDouble() ||
      picked != null &&
          seasons.listed.every((season) => season.malId != picked.malId)) {
    return null;
  }
  final season = seasons.listed[place];
  return switch (season.malId) {
    null => (null, null),
    final malId => (
      (malId: malId, title: '${manga.name} · ${season.name}'),
      number.toInt() - season.begins + 1,
    ),
  };
}

Future<(SkipShow?, int?)> skipLookupOf(
  Chapter episode, {
  required bool webInfo,
  SkipShow? picked,
  SkipShow? found,
}) async {
  final manga = episode.manga.value!;
  if (_seasonOf(manga, episode, picked) case final season?) return season;
  final show = await _showToAskAbout(manga, picked: picked, found: found);
  return (
    show,
    show == null ? null : await _skipNumberOf(show, episode, webInfo: webInfo),
  );
}

Future<int?> _skipNumberOf(
  SkipShow show,
  Chapter episode, {
  required bool webInfo,
}) async {
  final manga = episode.manga.value!;
  if (webInfo && hasWebShow(manga)) {
    final info = await showInfoStore.load(manga);
    if (info != null && info.malId == show.malId) {
      final number = matchEpisodes(
        manga.name ?? '',
        chapterRepository.getAllByMangaId(manga.id),
        info,
        now: DateTime.now(),
      )?.byChapter[episode.id]?.web.number;
      if (number != null) return number;
    }
  }
  return episodeNumberIn(show, manga.name ?? '', episode);
}

bool? _isAnime(Manga manga, SkipShow? picked) =>
    picked != null ||
        [1, 2].any(
          (tracker) =>
              trackRepository.getMediaIdBySyncAndManga(tracker, manga.id!) !=
                  null ||
              manga.idsOnTrackers[tracker] != null,
        )
    ? true
    : switch (showKindOf(manga.genre ?? const [])) {
        ShowKind.anime => true,
        ShowKind.series || ShowKind.variety || ShowKind.documentary => false,
        _ => null,
      };

Future<(String?, List<SkipSpan>)> skipTimesOf(
  Chapter episode, {
  required bool webInfo,
  required Future<List<SkipSpan>> Function(int malId, int number) aniSkip,
  required Future<(SkipSeries?, List<SkipSpan>)> Function() marked,
  SkipShow? picked,
  SkipShow? found,
  SkipSeries? series,
}) async {
  final anime = series != null ? false : _isAnime(episode.manga.value!, picked);
  // IMDb numbers anime seasons its own way
  final byImdb = anime != true || (await episodeQueryOf(episode)).film;
  String? name;
  Object? trouble;
  StackTrace? where;
  if (anime != false) {
    try {
      final (show, number) = await skipLookupOf(
        episode,
        webInfo: webInfo,
        picked: picked,
        found: found,
      );
      name = show?.title;
      if (show != null && number != null) {
        final times = await aniSkip(show.malId, number);
        if (times.isNotEmpty) return (name, times);
      }
    } catch (error, stack) {
      if (!byImdb) rethrow;
      (trouble, where) = (error, stack);
    }
  }
  if (byImdb) {
    final (other, times) = await marked();
    if (other != null && (times.isNotEmpty || name == null)) {
      return (other.title, times);
    }
  }
  if (trouble != null) Error.throwWithStackTrace(trouble, where!);
  return (name, const <SkipSpan>[]);
}

Future<void> keepSkipTimes(Chapter episode, {required bool webInfo}) async {
  try {
    final id = episode.mangaId!;
    final keptIn = await skipTimesDirectory();
    await skipTimesOf(
      episode,
      webInfo: webInfo,
      picked: airingStore.pickOf(id),
      found: airingStore.foundOf(id),
      series: airingStore.seriesOf(id),
      aniSkip: (malId, number) =>
          fetchSkipTimes(malId, number, Duration.zero, keptIn: keptIn),
      marked: () => MarkedTimes(
        ServiceNet(),
        keptIn: keptIn,
      ).of(episode, Duration.zero, picked: airingStore.seriesOf(id)),
    );
  } catch (error, stack) {
    recordError(
      error,
      stack: stack,
      source: 'skip_times',
      level: LogLevel.warning,
    );
  }
}
