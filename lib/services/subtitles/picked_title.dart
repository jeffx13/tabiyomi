import 'package:mangayomi/services/episode_query.dart';
import 'package:mangayomi/services/series_memory.dart';

({String imdb, String title, bool film, EpisodeQuery episode})? pickedTitleOf(
  EpisodeQuery playing,
) {
  final series = playing.seriesId;
  final memory = series == null ? null : SeriesMemory.read(series, 'subtitles');
  return switch (memory) {
    {
      'season': final int season,
      'imdb': final String imdb,
      'title': final String title,
    }
        when season == playing.season =>
      (
        imdb: imdb,
        title: title,
        film: memory['film'] == true,
        episode: switch (memory) {
          {'film': true} => playing.asFilm,
          {'asked': {'season': final int season, 'by': final int by}} =>
            playing.shifted(by, season: season),
          _ => playing,
        },
      ),
    _ => null,
  };
}
