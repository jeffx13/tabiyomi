import 'dart:io';

import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/book_voice/book_voice.dart';
import 'package:mangayomi/services/download_manager/video_choice.dart';
import 'package:mangayomi/services/releases/airing_store.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<void> loadSeriesPicks() async {
  try {
    final support = await getApplicationSupportDirectory();
    await SeriesPicks.load(File(p.join(support.path, 'series_picks.json')));
    BookVoice.instance.directory = Directory(
      p.join(support.path, 'book_voice'),
    );
    mangaRepository.onDeleted = BookVoice.instance.forget;
    pickedQualityOf = (id) => SeriesPicks.ofSource(id).quality;
    watchedAudioOf = (id, tracks) =>
        pickedSourceAudio(tracks, SeriesPicks.of(id).audio);
    startingAudioOf = (id, tracks) => startingSourceAudio(
      tracks,
      SeriesPicks.of(id).audio,
      settingsRepository.current.audioPreferredLanguages ?? '',
    );
    airingStore
      ..pickOf = ((id) => SeriesPicks.of(id).show)
      ..seriesOf = ((id) => SeriesPicks.of(id).series)
      ..foundOf = ((id) => SeriesPicks.of(id).foundShow)
      ..keepFound = (id, show) => SeriesPicks.of(id).foundShow = show;
  } catch (error, stack) {
    recordError(error, stack: stack, source: 'series_picks');
  }
}
