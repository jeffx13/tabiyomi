import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/services/episode_query.dart';
import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/subtitles/opensubtitles_source.dart';
import 'package:mangayomi/services/subtitles/subtitle_lines.dart';
import 'package:mangayomi/services/subtitles/subtitle_names.dart';
import 'package:mangayomi/services/subtitles/subtitle_options.dart';
import 'package:mangayomi/services/subtitles/subtitle_search.dart';
import 'package:mangayomi/services/subtitles/subtitle_source.dart';
import 'package:mangayomi/services/subtitles/subtitle_text.dart';
import 'package:mangayomi/services/subtitles/xunlei_source.dart';

import '../support/series_memory.dart';
import '../support/test_paths.dart';

String _srt(String text) =>
    [for (var i = 10; i < 30; i++) '$i\n00:00:$i,000 --> 00:00:$i,900\n$text\n']
        .join('\n');

const _chinese = '我们的时间到了，你为什么还在这里呢？';
const _japanese = 'これはテストの字幕です。どうもありがとうございます。';

ServiceNet _net({bool known = true}) => ServiceNet(
  client: MockClient((request) async {
    http.Response json(Object body) =>
        http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
    final uri = request.url;
    if (uri.path.contains('/catalog/')) {
      return json({
        'metas': [
          if (known) {'id': 'tt1', 'name': 'Show', 'type': 'series'},
        ],
      });
    }
    if (uri.host.startsWith('opensubtitles')) return http.Response('no', 403);
    if (uri.host.startsWith('api-shoulei')) {
      Map<String, Object> row(String name, String language, int length) => {
        'name': name,
        'languages': [language],
        'url': 'https://files.example/${Uri.encodeComponent(name)}',
        'duration': length,
      };
      return json({
        'data': [
          row('Show 05.srt', '简体', 1400000),
          row('Show 05 (1).srt', '简体', 1400000),
          row('Show.05.eng.srt', '英语', 400000),
          row('Show 04.srt', '简体', 1400000),
          row('Other 05.srt', '简体', 1400000),
          row('Show 05.chs.srt', '简体', 400000),
        ],
      });
    }
    return http.Response.bytes(
      utf8.encode(
        _srt(uri.path.endsWith('Show%2005.srt') ? _japanese : _chinese),
      ),
      200,
    );
  }),
);

class _Rows extends SubtitleSource {
  _Rows(this.rows);
  final List<SubtitleHit> rows;

  @override
  SubtitleSourceId get id => SubtitleSourceId.gestdown;

  @override
  Future<List<SubtitleHit>> find(SubtitleAsk ask) async => rows;
}

class _Slow extends SubtitleSource {
  final answer = Completer<List<SubtitleHit>>();

  @override
  SubtitleSourceId get id => SubtitleSourceId.gestdown;

  @override
  Future<List<SubtitleHit>> find(SubtitleAsk ask) => answer.future;
}

class _Names extends SubtitleSource {
  List<String> names = const [];

  @override
  SubtitleSourceId get id => SubtitleSourceId.gestdown;

  @override
  Future<List<SubtitleHit>> find(SubtitleAsk ask) async {
    names = (await ask.ids).names;
    return const [];
  }
}

void main() {
  late Directory cache;
  final memory = <String, Map<String, dynamic>>{};

  setUp(() {
    cache = testFolder();
    useSeriesMemory(memory);
  });

  SubtitleSearch search(int episode) {
    final net = _net();
    return SubtitleSearch(
      episode: EpisodeQuery(
        names: const ['Show'],
        episode: episode,
        seriesId: 1,
      ),
      length: const Duration(seconds: 1420),
      languages: const ['zh-Hans', 'en'],
      sources: [XunleiSource(net), OpenSubtitlesSource(net)],
      net: net,
      cache: () async => cache,
      options: const SubtitleOptions(),
    );
  }

  test('rows are ranked, a failing source is told on its own', () async {
    final found = search(5);
    await found.search();
    expect(found.hits.map((h) => h.name), [
      'Show 05.srt',
      'Show 05.chs.srt',
      'Show.05.eng.srt',
    ]);
    expect(found.sources.first.state, SubtitleSourceState.done);
    expect(found.sources.last.failure!.trouble, ServiceTrouble.keyRefused);
  });

  test('a file in another language is said so and the next taken', () async {
    final found = search(5);
    await found.search();
    final wrong = found.hits.first;
    final file = await found.take(wrong);
    expect(wrong.problem, SubtitleProblem.otherLanguage);
    expect(file!.hit.name, 'Show 05.chs.srt');
    expect(file.lines, hasLength(20));
    expect(File(file.path).readAsStringSync(), contains(_chinese));
    expect(memory['1 subtitles']!['source'], 'xunlei');
    expect(memory['1 subtitles']!['language'], 'zh-Hans');
  });

  SubtitleSearch one(
    Future<http.Response> Function(http.Request request) answer, {
    int episode = 5,
    List<String> languages = const ['en'],
  }) {
    final net = ServiceNet(client: MockClient(answer));
    return SubtitleSearch(
      episode: EpisodeQuery(
        names: const ['Show'],
        episode: episode,
        seriesId: 1,
      ),
      languages: languages,
      sources: const [],
      net: net,
      cache: () async => cache,
      options: const SubtitleOptions(),
    );
  }

  SubtitleHit hit(String name, {String language = 'en'}) => SubtitleHit(
    source: SubtitleSourceId.openSubtitles,
    language: language,
    name: name,
    url: Uri.parse('https://files.example/$name'),
  );

  group('the video has subtitles of its own', () {
    List<SubtitleLine> talk(int seed, String text) {
      final random = Random(seed);
      var at = 5000;
      return [
        for (var i = 0; i < 120; i++)
          () {
            final start = at += 400 + random.nextInt(6000);
            final end = at += 900 + random.nextInt(2500);
            return (
              start: Duration(milliseconds: start),
              end: Duration(milliseconds: end),
              text: text,
              second: null,
            );
          }(),
      ];
    }

    String entry(SubtitleLine line, int off) {
      String t(Duration d) => '${d + Duration(milliseconds: off)}'
          .padLeft(15, '0')
          .substring(0, 12);
      return '1\n${t(line.start)} --> ${t(line.end)}\n${line.text}\n';
    }

    String srt(List<SubtitleLine> lines, [int off = 0]) =>
        [for (final line in lines) entry(line, off)].join('\n');

    SubtitleSearch searchOf(Map<String, String> files) => SubtitleSearch(
      episode: const EpisodeQuery(names: ['Show'], episode: 5, seriesId: 1),
      languages: const ['en'],
      sources: [
        _Rows([
          for (final name in files.keys)
            SubtitleHit(
              source: SubtitleSourceId.gestdown,
              language: 'en',
              name: name,
              url: Uri.https('files.example', '/$name'),
            ),
        ]),
      ],
      net: ServiceNet(
        client: MockClient(
          (request) async =>
              http.Response(files[request.url.pathSegments.last]!, 200),
        ),
      ),
      cache: () async => cache,
      options: const SubtitleOptions(),
    )..ownLines = () async => talk(1, '私たちは行きます');

    test('a file for another release gets their times', () async {
      memory['1 subtitles'] = {'source': 'gestdown', 'season': 1};
      final found = searchOf({
        'Show 05.srt': srt(talk(1, 'We are going there'), 15400),
      });
      await found.search();
      final file = (await found.take(found.hits.single))!;
      final (first, own) = (file.lines.first, talk(1, '').first);
      expect(
        (first.start - own.start).inMilliseconds.abs(),
        lessThanOrEqualTo(50),
      );
      expect(
        parseSubtitleLines(File(file.path).readAsStringSync()).length,
        120,
      );
      expect(found.hits.single.timed, isTrue);
      expect(file.timedAnew, isTrue);
      expect((await found.take(found.hits.single))!.timedAnew, isFalse);
    });

    test(
      'a file of another episode is passed over, unless tapped again',
      () async {
        final found = searchOf({
          'Show 05 wrong.srt': srt(talk(2, 'We are going there')),
          'Show 05.srt': srt(talk(1, 'We are going there')),
        });
        await found.search();
        final wrong = found.hits.firstWhere((h) => h.name.contains('wrong'));
        expect((await found.take(wrong))!.hit.name, 'Show 05.srt');
        expect(wrong.problem, SubtitleProblem.otherEpisode);
        expect((await found.take(wrong))!.hit, wrong);
      },
    );

    test(
      'where none goes with them, the one tapped is taken as it is',
      () async {
        final found = searchOf({
          'Show 05 a.srt': srt(talk(2, 'We are going there')),
          'Show 05 b.srt': srt(talk(3, 'We are going there')),
        });
        await found.search();
        final tapped = found.hits.last;
        final file = (await found.take(tapped))!;
        expect(file.hit, tapped);
        expect(file.lines.first.start, isNot(talk(1, '').first.start));
        expect(found.hits.map((h) => h.problem), [null, null]);
      },
    );
  });

  test('a broken archive is passed over, and can be tapped again', () async {
    var down = true;
    final found = one((request) async {
      if (request.url.path.endsWith('bad.srt.gz')) {
        return http.Response.bytes([0x1F, 0x8B, 1, 2, 3], 200);
      }
      if (down) throw http.ClientException('offline', request.url);
      return http.Response(_srt('the words'), 200);
    });
    final bad = hit('bad.srt.gz'), good = hit('good.srt');
    found.hits.addAll([bad, good]);
    expect(await found.take(bad), isNull);
    expect(bad.problem, SubtitleProblem.broken);
    down = false;
    expect((await found.take(good))!.hit, good);
  });

  test('a pack without the episode is not taken for it', () async {
    final zip = ZipEncoder().encode(
      Archive()
        ..addFile(ArchiveFile.string('Show.S01E01.srt', _srt('a')))
        ..addFile(ArchiveFile.string('Show.S01E02.srt', _srt('b'))),
    );
    final found = one((_) async => http.Response.bytes(zip, 200));
    final pack = hit('pack.zip');
    found.hits.add(pack);
    expect(await found.take(pack), isNull);
  });

  test(
    'the next episode still knows the name the title was found by',
    () async {
      Future<List<String>> names(int episode, {bool known = true}) async {
        final asked = _Names();
        final net = _net(known: known);
        final search = SubtitleSearch(
          episode: EpisodeQuery(
            names: const ['节目'],
            episode: episode,
            seriesId: 1,
          ),
          languages: const ['en'],
          sources: [asked],
          net: net,
          cache: () async => cache,
          options: const SubtitleOptions(),
        );
        await search.search();
        await search.remember(hit('x.srt'));
        return asked.names;
      }

      expect(await names(1), contains('Show'));
      expect(await names(2, known: false), contains('Show'));
    },
  );

  test('the next episode goes on from one picked in another list', () async {
    final net = _net();
    SubtitleSearch asking(
      EpisodeQuery episode, {
      EpisodeQuery? playing,
      String? imdb,
    }) => SubtitleSearch(
      episode: episode,
      playing: playing,
      imdb: imdb,
      languages: const ['en'],
      sources: const [],
      net: net,
      cache: () async => cache,
      options: const SubtitleOptions(),
    );
    (int, int?) at(SubtitleSearch search) =>
        (search.episode.season, search.episode.episode);

    const playing = EpisodeQuery(
      names: ['Show: The Fifth Arc'],
      episode: 3,
      seriesId: 1,
    );
    final picked = asking(
      const EpisodeQuery(names: ['Show'], season: 5, episode: 4, seriesId: 1),
      playing: playing,
      imdb: 'tt5',
    );
    await picked.search();
    await picked.remember(hit('x.srt'));

    final next = asking(playing.shifted(1));
    expect(at(next), (5, 5));
    expect(next.show!.imdb, 'tt5');
    await next.search();
    await next.remember(hit('y.srt'));
    expect(at(asking(playing.shifted(2))), (5, 6));
    expect(at(asking(playing.shifted(0, season: 2))), (2, 3));
  });

  test('a film picked for the only episode of a source stays a film', () async {
    const playing = EpisodeQuery(names: ['Show'], episode: 1, seriesId: 1);
    memory['1 subtitles'] = {
      'season': 1,
      'imdb': 'tt9',
      'title': 'Show',
      'film': true,
    };
    final next = SubtitleSearch(
      episode: playing,
      languages: const ['en'],
      sources: const [],
      net: _net(),
      options: const SubtitleOptions(),
    );
    expect((next.episode.film, next.episode.episode), (true, null));
  });

  test('the second line goes on with the release picked for it', () async {
    memory['1 subtitles'] = {
      'season': 1,
      'language': 'en',
      'source': 'gestdown',
      'pattern': originPattern('[One] Show 04.srt'),
      'second': {
        'language': 'zh-Hans',
        'source': 'gestdown',
        'pattern': originPattern('[Two] Show 04.srt'),
      },
    };
    final net = _net();
    final search = SubtitleSearch(
      episode: const EpisodeQuery(names: ['Show'], episode: 5, seriesId: 1),
      languages: const ['zh-Hans', 'en'],
      sources: [
        _Rows([
          for (final release in ['One', 'Two'])
            for (final language in ['en', 'zh-Hans'])
              SubtitleHit(
                source: SubtitleSourceId.gestdown,
                language: language,
                name: '[$release] Show 05.srt',
                url: Uri.parse('https://files.example/$release/$language'),
              ),
        ]),
      ],
      net: net,
      cache: () async => cache,
      options: const SubtitleOptions(),
    );
    expect((await search.auto(second: true))!.hit.name, contains('Two'));
  });

  test('a title that could not be looked up is looked up again', () async {
    var down = true;
    final net = ServiceNet(
      client: MockClient((request) async {
        final uri = request.url;
        if (uri.path.contains('/catalog/')) {
          if (down) return http.Response('busy', 503);
          return http.Response(
            '{"metas": [{"id": "tt1", "name": "Show", "type": "series"}]}',
            200,
          );
        }
        return http.Response(
          '{"subtitles": [{"id": "1", "url": "https://files.example/1", '
          '"lang": "eng", "subtitleFileName": "Show.S01E05.srt"}]}',
          200,
        );
      }),
    );
    final found = SubtitleSearch(
      episode: const EpisodeQuery(names: ['Show'], episode: 5, seriesId: 1),
      languages: const ['en'],
      sources: [OpenSubtitlesSource(net)],
      net: net,
      cache: () async => cache,
      options: const SubtitleOptions(),
    );
    await found.search();
    expect(found.sources.single.state, SubtitleSourceState.failed);
    down = false;
    await found.retry(SubtitleSourceId.openSubtitles);
    expect(found.sources.single.state, SubtitleSourceState.done);
    expect(found.hits.single.name, 'Show.S01E05.srt');
  });

  test('only an answer without the episode counts as one it lacks', () async {
    var down = true;
    SubtitleSearch found() {
      final net = ServiceNet(
        client: MockClient((request) async {
          if (down) throw http.ClientException('offline', request.url);
          return http.Response('{}', 200);
        }),
      );
      return SubtitleSearch(
        episode: const EpisodeQuery(names: ['Show'], episode: 5, seriesId: 1),
        languages: const ['en'],
        sources: [OpenSubtitlesSource(net)],
        net: net,
        cache: () async => cache,
        options: const SubtitleOptions(),
      );
    }

    memory['1 subtitles'] = {'language': 'en', 'season': 1, 'imdb': 'tt1'};
    expect(await found().auto(), isNull);
    expect(found().wantedByItself, 'en');
    down = false;
    expect(await found().auto(), isNull);
    expect(found().wantedByItself, isNull);
  });

  test('a key in an address never reaches the log', () {
    final failure = ServiceFailure.of(
      http.ClientException(
        'refused',
        Uri.parse('https://api.example/s?api_key=SECRET&q=1'),
      ),
    );
    expect('$failure', isNot(contains('SECRET')));
  });

  test('the language of a text is told by its letters', () {
    expect(languagesOfText('$_japanese\n' * 5), ['ja']);
    expect(languagesOfText('$_chinese\n$_japanese\n' * 5), ['zh-Hans', 'ja']);
    expect(languagesOfText('我們的時間到了你為什麼' * 20), ['zh-Hant']);
    expect(languagesOfText('من فکر می‌کنم که این چیز بزرگی است ' * 20), ['fa']);
    expect(languagesOfText('أعتقد أن هذا شيء كبير جدا يا صديقي ' * 20), ['ar']);
  });

  test('a file in Chinese and Japanese is taken under either label', () async {
    for (final language in ['zh-Hans', 'ja']) {
      final found = one(
        (_) async => http.Response.bytes(
          utf8.encode(_srt('$_chinese\n$_japanese')),
          200,
        ),
        languages: [language],
      );
      final both = hit('Show [05].chs&jpn.ass', language: language);
      expect((await found.take(both))?.language, language);
      expect(both.problem, isNull);
    }
  });

  test('a source switched off while it searches stays off', () async {
    final slow = _Slow();
    final found = SubtitleSearch(
      episode: const EpisodeQuery(names: ['Show'], episode: 5),
      languages: const ['en'],
      sources: [slow],
      net: _net(),
      cache: () async => cache,
      options: const SubtitleOptions(),
    );
    final searching = found.search();
    await pumpEventQueue();
    await found.setOn(slow.id, false);
    slow.answer.complete([hit('Show 05.srt')]);
    await searching;
    expect(found.hits, isEmpty);
    expect(found.sources.single.state, SubtitleSourceState.off);
  });

  test('a panel closed while a file loads remembers its own title', () async {
    memory['1 subtitles'] = {'imdb': 'tt9', 'title': 'Another'};
    final loading = Completer<void>();
    final net = ServiceNet(
      client: MockClient((request) async {
        await loading.future;
        return http.Response(_srt('the words of the film'), 200);
      }),
    );
    final found = SubtitleSearch(
      episode: const EpisodeQuery(names: ['Show'], episode: 5, seriesId: 1),
      languages: const ['en'],
      sources: [
        _Rows([hit('Show 05.srt')]),
      ],
      net: net,
      imdb: 'tt1',
      cache: () async => cache,
      options: const SubtitleOptions(),
    );
    await found.search();
    final taken = found.take(found.hits.single);
    await pumpEventQueue();
    found.dispose();
    loading.complete();
    expect(await taken, isNotNull);
    expect(memory['1 subtitles']!['imdb'], 'tt1');
  });

  test('a language nobody asked for is known by three letters too', () {
    expect(languageOfLabel('swe'), 'swe');
    expect(languageOfLabel('deu'), 'de');
    expect(languageOfLabel('und'), unknownLanguage);
  });

  test('subtitle files come out of a zip, a 7z gives none', () async {
    final zip = ZipEncoder().encode(
      Archive()
        ..addFile(ArchiveFile.string('a/x.srt', _srt('a')))
        ..addFile(ArchiveFile.string('readme.txt', 'no')),
    );
    expect((await subtitleFilesIn(zip, 'x.zip')).map((f) => f.name), [
      'a/x.srt',
    ]);
    expect(await subtitleFilesIn([0x37, 0x7A, 0xBC, 0xAF, 0], 'x.7z'), isEmpty);
  });

  test('lines of SRT, VTT and ASS, two languages told apart', () {
    final srt = parseSubtitleLines(
      '1\n00:00:01,500 --> 00:00:02,000\n<i>你好</i>\nHello\n',
    );
    expect(srt.single.start, const Duration(milliseconds: 1500));
    expect((srt.single.text, srt.single.second), ('你好', 'Hello'));
    final vtt = parseSubtitleLines(
      'WEBVTT\n\n00:01.000 --> 00:02.000 line:0\nOne,\ntwo\n',
    );
    expect((vtt.single.text, vtt.single.second), ('One,\ntwo', null));
    final ass = parseSubtitleLines(
      '[Events]\n'
      'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, '
      'Effect, Text\n'
      'Dialogue: 0,0:00:03.00,0:00:04.00,D,,0,0,0,,{\\pos(1,2)}Yes, sir\\N是的\n'
      'Dialogue: 0,0:00:01.00,0:00:02.00,D,,0,0,0,,{\\p1}m 0 0 l 9 9{\\p0}\n',
    );
    expect((ass.single.text, ass.single.second), ('Yes, sir', '是的'));
  });

  test('a title that names its season is asked for without it', () {
    expect(XunleiSource.queryOf('庆余年 第二季', 2, 10, false), '庆余年 第2季 10');
  });

  test('a title is asked for up to its colon, unless that is no name', () {
    String query(String name) => XunleiSource.queryOf(name, 1, 1, false);
    expect(query('鬼灭之刃：无限列车篇'), '鬼灭之刃 01');
    expect(query('Re：从零开始的异世界生活'), 'Re：从零开始的异世界生活 01');
    expect(query('Re:ZERO'), 'Re:ZERO 01');
  });

  test('a name says its season and episode', () {
    expect(numbersIn('Show.S02E05.720p.srt'), (2, 5));
    expect(numbersIn('[Group] Show - 05 [1080p].ass'), (null, 5));
    expect(numbersIn('庆余年 第二季 第10集.srt'), (2, 10));
    expect(numbersIn('葬送的芙莉莲 05.srt'), (null, 5));
    expect(numbersIn('Show.05.chs&eng.ass'), (null, 5));
    expect(numbersIn('Show.05.chs_eng.ass'), (null, 5));
    expect(numbersIn('Film (2023).srt'), (null, null));
    expect(namesShow('葬送的芙莉蓮 05.srt', const ['葬送的芙莉莲']), isTrue);
  });
}
