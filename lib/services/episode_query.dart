import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/discovery/title_match.dart';
import 'package:mangayomi/services/releases/airing_store.dart';
import 'package:mangayomi/services/show_info.dart';
import 'package:mangayomi/services/show_issue.dart';
import 'package:mangayomi/services/show_kind.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

class EpisodeQuery {
  const EpisodeQuery({
    required this.names,
    this.season = 1,
    this.episode,
    this.issue,
    this.kind,
    this.film = false,
    this.alone = false,
    this.malId,
    this.aniListId,
    this.seriesId,
    this.fileName = '',
  });

  final List<String> names;
  final int season;

  final int? episode;

  final ShowIssue? issue;

  final ShowKind? kind;
  final bool film;

  final bool alone;
  final int? malId, aniListId;

  final int? seriesId;

  final String fileName;

  String get title => names.isEmpty ? '' : names.first;

  bool? get isAnime => switch (kind) {
    ShowKind.anime => true,
    ShowKind.series || ShowKind.variety || ShowKind.documentary => false,
    _ => malId != null || aniListId != null ? true : null,
  };

  EpisodeQuery shifted(int by, {int? season}) =>
      episode == null || by == 0 && (season ?? this.season) == this.season
      ? this
      : _with(
          season: season ?? this.season,
          episode: episode! + by,
          film: film,
        );

  EpisodeQuery get asFilm => film ? this : _with(season: 1, film: true);

  EpisodeQuery _with({required int season, int? episode, required bool film}) =>
      EpisodeQuery(
        names: names,
        season: season,
        episode: episode,
        issue: issue,
        kind: kind,
        film: film,
        alone: alone,
        malId: malId,
        aniListId: aniListId,
        seriesId: seriesId,
        fileName: fileName,
      );
}

Future<EpisodeQuery> episodeQueryOf(Chapter episode) async {
  final manga = episode.manga.value!;
  final title = manga.name ?? '';
  final recognition = ChapterRecognition();
  final (_, number) = recognition.seasonAndNumberOf(title, episode);
  final (said, _) = recognition.rawSeasonAndNumber(title, episode.name ?? '');
  final info = await showInfoStore.load(manga);
  final show = airingStore.peek(manga)?.show;
  int? linked(int sync) =>
      trackRepository.getMediaIdBySyncAndManga(sync, manga.id!) ??
      manga.idsOnTrackers[sync];
  final name = episode.name ?? '';
  final uploaded = int.tryParse(episode.dateUpload ?? '') ?? 0;
  final kind = showKindOf(manga.genre ?? const []);
  final issue =
      kind == ShowKind.variety && !ShowIssue.namesEpisode(name) ||
          kind != ShowKind.anime && ShowIssue.names(name)
      ? ShowIssue.read(
          name,
          show: title,
          day: uploaded > 0 ? ShowIssue.dayOf(uploaded) : null,
        )
      : null;
  final rows = chapterRepository.getAllByMangaId(manga.id).length;
  final counted = !(episode.isExtra ?? false) || ShowIssue.namesEpisode(name);
  final whole =
      issue == null &&
          counted &&
          number != null &&
          number >= 1 &&
          number == number.roundToDouble() &&
          !_quality.hasMatch(name)
      ? number.toInt()
      : null;
  final film =
      issue == null &&
      (kind == ShowKind.film
          ? rows <= 4
          : rows == 1 && (whole == null || title.contains('剧场版')));
  return EpisodeQuery(
    names: {
      title,
      ?info?.showTitle,
      ?show?.title,
      ...?info?.names,
    }.where((name) => name.trim().isNotEmpty).toList(),
    season: said > 0 ? said : showKey(title).season,
    episode: film || ChapterRecognition.namesSpecial(title, name)
        ? null
        : whole,
    issue: issue,
    kind: kind,
    film: film,
    alone: rows == 1,
    malId: linked(1) ?? info?.malId,
    aniListId: linked(2) ?? info?.aniListId,
    seriesId: manga.id,
    fileName: name,
  );
}

final _quality = RegExp(
  r'^\s*(?:(?:hd|bd|web|uhd|超清|高清|蓝光)[\s-]*)*(?:[0-9]{3,4}\s*[pi]|[248]k)',
  caseSensitive: false,
);
