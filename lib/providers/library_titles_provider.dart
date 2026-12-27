import 'package:async/async.dart' show StreamGroup;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/discovery/library_titles.dart';
import 'package:mangayomi/utils/stream_throttle.dart';

final libraryTitlesProvider = Provider.autoDispose<LibraryTitles>((ref) {
  ref.watch(_changesProvider);
  return LibraryTitles();
});

final _changesProvider = StreamProvider.autoDispose<int>((ref) {
  const pace = Duration(seconds: 1);
  var n = 0;
  return rereading(
    StreamGroup.merge([
      mangaRepository.watchLazy(),
      trackRepository.watchLazy(),
      chapterRepository.watchChanges(pace: pace),
    ]),
    () => ++n,
    pace: pace,
  );
});
