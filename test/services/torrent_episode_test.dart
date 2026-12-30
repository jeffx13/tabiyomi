import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/services/get_video_list.dart';
import 'package:mangayomi/services/source_workers.dart';

import '../support/test_db.dart';
import '../support/test_paths.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
  });

  Future<Chapter> episode(String url, {String? torrent}) async {
    final folder = useTestFolders();
    await openTestDb();
    addTearDown(sourceWorkers.stop);
    final engine = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => engine.close(force: true));
    engine.listen((request) {
      final asked = request.uri.queryParameters['magnet'];
      final response = request.response;
      if (request.uri.path == '/') {
        response.write('Torrent server is running');
      } else if (torrent != null && asked == torrent) {
        response.write(
          '#EXTM3U\n#EXTINF:-1,Episode 1.mkv\n'
          'http://127.0.0.1:${engine.port}/torrent/stream?infohash=${'a' * 40}\n',
        );
      } else {
        response
          ..statusCode = 500
          ..write('no torrent there');
      }
      response.close();
    });
    late final Chapter episode;
    isar.writeTxnSync(() {
      isar.settings.putSync(
        Settings()
          ..downloadLocation = folder.path
          ..btServerPort = engine.port,
      );
      isar.sources.putSync(
        Source()
          ..id = 1
          ..name = 'Torrents'
          ..lang = 'en'
          ..typeSource = 'torrent'
          ..isAdded = true
          ..itemType = ItemType.anime
          ..sourceCodeLanguage = SourceCodeLanguage.javascript
          ..sourceCode =
              'class DefaultExtension extends MProvider { '
              'async getVideoList(url) { throw new Error("its page is gone"); }'
              ' }',
      );
      final manga = Manga(
        id: 1,
        source: 'Torrents',
        author: '',
        artist: '',
        genre: const [],
        imageUrl: null,
        lang: 'en',
        link: '/show',
        name: 'Show',
        status: Status.ongoing,
        description: '',
        sourceId: 1,
        itemType: ItemType.anime,
      );
      isar.mangas.putSync(manga);
      episode = Chapter(id: 1, mangaId: 1, name: 'Episode 1', url: url)
        ..manga.value = manga;
      isar.chapters.putSync(episode);
      episode.manga.saveSync();
    });
    return episode;
  }

  Future<List<Video>> videosOf(Chapter episode) async {
    final container = ProviderContainer(retry: (_, _) => null);
    addTearDown(container.dispose);
    final list = container.listen(
      getVideoListProvider(episode: episode).future,
      (_, _) {},
    );
    return (await list.read()).$1;
  }

  test('a torrent source that fails is named, not the engine', () async {
    await expectLater(
      videosOf(await episode('/episode/1')),
      throwsA(
        predicate((Object e) => '$e'.contains('its page is gone'), 'its error'),
      ),
    );
  });

  test('an episode that is a torrent itself plays all the same', () async {
    final magnet = 'magnet:?xt=urn:btih:${'a' * 40}';
    final videos = await videosOf(await episode(magnet, torrent: magnet));
    expect(videos.single.quality, 'Episode 1');
  });
}
