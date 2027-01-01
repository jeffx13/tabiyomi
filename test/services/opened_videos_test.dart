import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/modules/player/providers/anime_player_controller_provider.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/get_video_list.dart';
import 'package:mangayomi/services/local_books/local_folder_edits.dart';
import 'package:mangayomi/services/local_books/open_messages.dart';
import 'package:mangayomi/services/opened_videos.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';

import '../support/test_db.dart';
import '../support/test_paths.dart';

void main() {
  late Isar database;
  late ProviderContainer container;

  setUp(() async {
    database = await openTestDb();
    await database.writeTxn(() => database.settings.put(Settings()));
    container = ProviderContainer(retry: (_, _) => null);
    addTearDown(container.dispose);
  });

  VideoFile file(String name, {int size = 7}) =>
      (name: name, path: '/videos/$name', size: size);

  AnimeStreamController controller(Chapter episode) =>
      container.read(animeStreamControllerProvider(episode: episode).notifier);

  test('picked files play in turn, keep their places and leave no History, '
      'and a place survives picking again', () async {
    final first = await keepOpenedVideos([
      file('Show - 01.mkv'),
      file('Show - 02.mkv'),
    ]);
    final manga = first.manga.value!;
    expect(manga.name, 'Show');
    expect(manga.favorite, isNot(true));
    expect(
      [for (final c in manga.getChapterListForReading()) c.name],
      ['Show - 01', 'Show - 02'],
    );

    final player = controller(first);
    expect(player.getNextEpisode().name, 'Show - 02');
    player.setCurrentPosition(
      const Duration(minutes: 5),
      const Duration(minutes: 24),
      save: true,
    );
    await player.setHistoryUpdate();
    await Future<void>.delayed(Duration.zero);
    expect(await database.historys.count(), 0);

    expect(mangaRepository.isLibraryEmpty(), isTrue);
    expect(await nothingToLose(), isTrue);

    final again = await keepOpenedVideos([file('Show - 01.mkv')]);
    expect(controller(again).getCurrentPosition(), const Duration(minutes: 5));
  });

  test('the list of remembered files keeps itself short', () async {
    for (var i = 0; i < 60; i++) {
      await keepOpenedVideos([file('$i.mp4')]);
    }
    expect(await database.chapters.count(), 50);
    expect(await database.mangas.count(), 50);
  });

  test('a release name says which show it is', () {
    expect(videoSeriesName('[Group] My Show - 12 [1080p].mkv'), 'My Show');
    expect(videoSeriesName('My.Show.S01E03.mp4'), 'My Show');
    expect(videoSeriesName('凡人修仙传 第202集.mp4'), '凡人修仙传');
    expect(videoSeriesName('Steins Gate 0.mkv'), 'Steins Gate 0');
  });

  Future<Video> played(Chapter episode) async {
    final kept = container.listen(
      getVideoListProvider(episode: episode).future,
      (_, _) {},
    );
    final (videos, local, _, _) = await kept.read();
    expect(local, isTrue);
    return videos.single;
  }

  test('a file plays where it lies, and the subtitle files of its name come '
      'along', () async {
    final folder = useTestFolders();
    for (final name in ['a.mkv', 'a.srt', 'a.en.ass', 'ab.srt', 'a.txt']) {
      File('${folder.path}/$name').createSync();
    }
    final path = '${folder.path}/a.mkv';
    final video = await played(
      await keepOpenedVideos([(name: 'a.mkv', path: path, size: 7)]),
    );
    expect(video.url, path);
    expect([for (final track in video.subtitles!) track.label], ['a', 'en']);
  });

  test('a file that is gone is told as such, and its place waits', () async {
    final folder = useTestFolders();
    final path = '${folder.path}/gone.mkv';
    final chapter = await keepOpenedVideos([
      (name: 'gone.mkv', path: path, size: 7),
    ]);
    await expectLater(played(chapter), throwsA(isA<OpenedVideoGone>()));
    expect(await database.chapters.count(), 1);
  });

  test('a file iCloud holds back is not gone', () async {
    final folder = useTestFolders();
    File('${folder.path}/.far.mkv.icloud').createSync();
    final chapter = await keepOpenedVideos([
      (name: 'far.mkv', path: '${folder.path}/far.mkv', size: 7),
    ]);
    await expectLater(played(chapter), throwsA(isA<LocalFileUnavailable>()));
  });

  test(
    'a film another Android app hands over plays from its address',
    () async {
      useTestFolders();
      const path = 'content://media/external/video/media/36';
      final video = await played(
        await keepOpenedVideos([(name: 'film.mp4', path: path, size: 7)]),
      );
      expect(video.url, path);
      expect(video.subtitles, isEmpty);
    },
  );
}
