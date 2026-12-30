import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/danmaku.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/danmaku_provider.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/danmaku/danmaku_search.dart';
import 'package:mangayomi/services/get_video_list.dart';
import 'package:path/path.dart' as p;

import '../support/test_db.dart';
import '../support/titles.dart';

class _Search extends DanmakuSearch {
  _Search({this.given = false, this.own = true, this.shown = const []})
    : super(query: () async => throw UnimplementedError(), platforms: const []);

  final bool given, own;
  final List<Danmaku> shown;

  @override
  bool get ownOn => own;
  @override
  Future<bool> chosen() async => given;
  @override
  Future<List<Danmaku>> everything() async => [
    const Danmaku(2, 'theirs').foundAt(2),
  ];
  @override
  List<Danmaku> get comments => shown;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('danmaku'));
  tearDown(() => dir.deleteSync(recursive: true));

  void write(String name, String content) =>
      File(p.join(dir.path, danmakuFileName(name))).writeAsStringSync(content);

  test('a saved file reads back as the comments it holds', () async {
    write(
      'Episode 1',
      '[{"time":12,"text":"hi"},{"time":3.5,"text":"yo","mode":5}]',
    );
    final comments = await readSavedDanmaku(dir, 'Episode 1');
    expect(comments!.map((c) => (c.time, c.text, c.mode)), [
      (12.0, 'hi', 1),
      (3.5, 'yo', 5),
    ]);
  });

  test(
    'no file is null, so the next directory or the source is asked',
    () async {
      expect(await readSavedDanmaku(dir, 'Episode 1'), isNull);
      write('Episode 2', '[]');
      expect(await readSavedDanmaku(dir, 'Episode 1'), isNull);
      expect(await readSavedDanmaku(dir, 'Episode 2'), isEmpty);
    },
  );

  test('a damaged file is not read as comments', () async {
    for (final content in ['{"not":"a list"', '{"time":1}']) {
      write('Episode 1', content);
      await expectLater(
        readSavedDanmaku(dir, 'Episode 1'),
        throwsA(anything),
        reason: content,
      );
    }
  });

  group('a series with comments of its source', () {
    late Chapter episode;
    setUp(() async {
      await openTestDb();
      await sourceRepository.save(
        Source()
          ..id = 1
          ..name = 'Demo'
          ..lang = 'zh'
          ..isAdded = true
          ..itemType = ItemType.anime
          ..sourceCodeLanguage = SourceCodeLanguage.javascript
          ..sourceCode =
              'class DefaultExtension extends MProvider { '
              "async getDanmaku(url) { return [{time: 1, text: 'own'}]; } }",
      );
      episode = Chapter(name: 'Episode 1', url: '/1', mangaId: 1)
        ..manga.value = (testManga(name: 'Show')
          ..source = 'Demo'
          ..lang = 'zh'
          ..sourceId = 1);
    });

    Future<List<String>> kept(_Search search) async => [
      for (final comment in (await danmakuToKeep(
        episode,
        '',
        (_) => search,
      )).comments)
        '${comment.text}${comment.elsewhere ? ' from elsewhere' : ''}',
    ];

    test('is downloaded with what it was given by hand, too', () async {
      expect(await kept(_Search()), ['own']);
      expect(await kept(_Search(given: true)), [
        'own',
        'theirs from elsewhere',
      ]);
    });

    test('shows a download as its choices say', () async {
      final saved = [
        const Danmaku(1, 'own'),
        const Danmaku(2, 'theirs').foundAt(2),
      ].map((comment) => Danmaku.fromJson(comment.toJson())).toList();
      Future<(String, int)> shown(_Search search) async {
        final container = ProviderContainer(
          overrides: [
            getDanmakuProvider.overrideWith((ref, _) async => saved),
            danmakuSearchFactoryProvider.overrideWithValue((_) => search),
          ],
        );
        addTearDown(container.dispose);
        container.listen(episodeDanmakuProvider(episode), (_, _) {});
        container.listen(danmakuElsewhereProvider(episode), (_, _) {});
        await container.read(getDanmakuProvider(episode: episode).future);
        return (
          [
            for (final comment
                in container.read(episodeDanmakuProvider(episode)).value!)
              comment.text,
          ].join(' '),
          container.read(danmakuElsewhereProvider(episode)),
        );
      }

      expect(await shown(_Search()), ('own theirs', 1));
      expect(await shown(_Search(own: false)), ('theirs', 1));
      final found = [const Danmaku(3, 'newer').foundAt(3)];
      expect(await shown(_Search(shown: found)), ('own newer', 1));
      expect(await shown(_Search(own: false, shown: found)), ('newer', 1));
    });
  });
}
