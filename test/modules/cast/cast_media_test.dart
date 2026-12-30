import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/modules/cast/cast_media.dart';
import 'package:mangayomi/modules/cast/casting.dart';
import 'package:mangayomi/modules/cast/ts_playlist.dart';
import 'package:mangayomi/modules/cast/web_vtt.dart';
import 'package:mangayomi/services/http/hls_playlist.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';
import 'package:mangayomi/services/local_books/readable_file.dart';

List<int> _packet({int pid = 0x100, int? pts, bool key = false}) {
  final bytes = [
    0x47,
    0x40 | pid >> 8,
    pid & 0xFF,
    0x30,
    1,
    key ? 0x40 : 0,
    if (pts != null) ...[
      0,
      0,
      1,
      0xE0,
      0,
      0,
      0x80,
      0x80,
      5,
      0x21 | pts >> 29 & 0x0E,
      pts >> 22 & 0xFF,
      pts >> 14 & 0xFE | 1,
      pts >> 7 & 0xFF,
      pts << 1 & 0xFE | 1,
    ],
  ];
  return [...bytes, ...List.filled(188 - bytes.length, 0xFF)];
}

List<int> _stream(int seconds, {int from = 90000}) => [
  for (var s = 0; s < seconds; s += 2) ...[
    ..._packet(pid: 0),
    ..._packet(pts: from + s * 90000, key: true),
    ..._packet(pts: from + s * 90000 + 3000),
  ],
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding blocks real network
  HttpOverrides.global = null;

  late HttpServer upstream;
  late Directory dir;
  final asked = <(String, Map<String, String?>)>[];
  final client = http.Client();
  String origin() => 'http://127.0.0.1:${upstream.port}';

  setUp(() async {
    asked.clear();
    dir = await Directory.systemTemp.createTemp('cast');
    upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((request) async {
      asked.add((
        request.uri.path,
        {
          for (final name in ['referer', 'cookie', 'range'])
            name: request.headers.value(name),
        },
      ));
      final body = switch (request.uri.path) {
        '/show/index.m3u8' =>
          '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\nseg1.html\n'
              '#EXT-X-ENDLIST\n',
        '/show/master.m3u8' =>
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nindex.m3u8\n',
        '/sub.srt' => '1\n00:00:01,500 --> 00:00:02,000\n{\\an8}Hello\n',
        _ => 'segment',
      };
      request.response.write(body);
      await request.response.close();
    });
  });

  tearDown(() async {
    await upstream.close(force: true);
    await dir.delete(recursive: true);
  });

  String last(String playlist) => const LineSplitter()
      .convert(playlist)
      .lastWhere((l) => l.startsWith('h'));

  test('the proxy on the network adds the headers, keeps to its token and '
      'stops', () async {
    final proxy = HlsProxyService.at(InternetAddress.anyIPv4);
    Uri here(String url) => Uri.parse(url).replace(host: '127.0.0.1');
    final url = here(
      await proxy.createUrl('${origin()}/show/index.m3u8', {
        'referer': 'https://site.example/',
        'cookie': 'id=1',
      }),
    );

    final playlist = await client.get(url);
    expect(playlist.headers['access-control-allow-origin'], '*');
    expect(playlist.body, isNot(contains('seg1.html')));
    final segment = here(last(playlist.body));
    final part = await client.get(segment, headers: {'range': 'bytes=0-3'});
    expect(part.headers['content-type'], 'video/mp2t');
    expect(asked.last.$1, '/show/seg1.html');
    expect(asked.last.$2, {
      'referer': 'https://site.example/',
      'cookie': 'id=1',
      'range': 'bytes=0-3',
    });

    final preflight = await client.send(http.Request('OPTIONS', segment));
    expect(preflight.statusCode, HttpStatus.noContent);
    final guessed = url.replace(
      pathSegments: ['not-the-token', 'playlist.m3u8'],
    );
    expect((await client.get(guessed)).statusCode, HttpStatus.notFound);
    final before = asked.length;
    final elsewhere = url.replace(
      queryParameters: {
        'url': base64Url.encode(utf8.encode('${origin()}/private')),
      },
    );
    expect((await client.get(elsewhere)).statusCode, HttpStatus.notFound);
    expect(asked, hasLength(before));
    final own = Uri.dataFromString(
      '#EXTM3U\n#EXTINF:4,\n${origin()}/private\n',
    );
    final forged = url.replace(
      queryParameters: {'url': base64Url.encode(utf8.encode('$own'))},
    );
    expect((await client.get(forged)).statusCode, HttpStatus.notFound);

    await proxy.stop();
    await expectLater(client.get(url), throwsA(isA<http.ClientException>()));
  });

  test(
    'a proxy cut off without a word is noticed before the next video',
    () async {
      final proxy = HlsProxyService.at(InternetAddress.loopbackIPv4);
      Future<String> text(String name) =>
          proxy.createTextUrl(name, ContentType.text, () async => name);
      final before = Uri.parse(await text('a.txt'));
      await proxy.debugCutOff(told: false);
      final after = Uri.parse(await text('b.txt'));
      expect(after.port, before.port);
      expect((await client.get(before)).body, 'a.txt');
      expect((await client.get(after)).body, 'b.txt');
      await proxy.stop();
    },
  );

  test('a proxy ended while it looks for its socket stays ended', () async {
    final proxy = HlsProxyService.at(InternetAddress.loopbackIPv4);
    final url = Uri.parse(
      await proxy.createTextUrl('a.txt', ContentType.text, () async => 'here'),
    );
    final asked = expectLater(
      proxy.createTextUrl('b.txt', ContentType.text, () async => 'there'),
      throwsA(isA<SocketException>()),
    );
    await proxy.stop();
    await asked;
    await expectLater(client.get(url), throwsA(isA<http.ClientException>()));
  });

  test('a proxy that was cut off listens again where it did', () async {
    final proxy = HlsProxyService.at(InternetAddress.loopbackIPv4);
    final url = Uri.parse(
      await proxy.createTextUrl('a.txt', ContentType.text, () async => 'here'),
    );
    await proxy.debugCutOff();
    final waiting = Stopwatch()..start();
    while (true) {
      try {
        expect((await client.get(url)).body, 'here');
        break;
      } on http.ClientException {
        if (waiting.elapsed > const Duration(seconds: 5)) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }
    await proxy.stop();
  });

  void lend(Map<String, Uint8List> films) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('com.kodjodevf.mangayomi.opened_files');
    messenger.setMockMethodCallHandler(channel, (call) async {
      final {'address': address, 'start': int start, 'most': int most} =
          call.arguments as Map;
      final film = films[address];
      return film == null
          ? null
          : {
              'size': film.length,
              'bytes': film.sublist(start, min(film.length, start + most)),
            };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  for (final lent in [false, true]) {
    test('a file ${lent ? 'another app lends ' : ''}is served whole or in the '
        'part asked for', () async {
      final file = File('${dir.path}/episode 1.mp4');
      await file.writeAsString('0123456789');
      lend({'content://films/1': file.readAsBytesSync()});
      final serving = CastServing(InternetAddress.loopbackIPv4);
      final source = lent
          ? const CastSource(
              url: 'content://films/1',
              container: 'mov,mp4,m4a',
              isLocal: true,
            )
          : CastSource(url: file.path, isLocal: true);
      expect(serving.direct(source, CastKind.chromecast), isFalse);
      final load = await serving.load(source, CastKind.chromecast, own: false);
      expect(load.contentType, 'video/mp4');
      final url = Uri.parse(load.url);
      Future<http.Response> range(String value) =>
          client.get(url, headers: {'range': value});

      final whole = await client.get(url);
      expect(
        (whole.body, whole.headers['accept-ranges']),
        ('0123456789', 'bytes'),
      );
      final middle = await range('bytes=2-5');
      expect((middle.statusCode, middle.body), (206, '2345'));
      expect(middle.headers['content-range'], 'bytes 2-5/10');
      expect((await range('bytes=7-')).body, '789');
      expect((await range('bytes=-3')).body, '789');
      expect((await range('bytes=20-')).statusCode, 416);
      final head = await client.head(url);
      expect((head.statusCode, head.headers['content-length']), (200, '10'));

      final gone = await serving.load(
        CastSource(
          url: lent ? 'content://films/2' : '${dir.path}/gone.mp4',
          container: 'mp4',
          isLocal: true,
        ),
        CastKind.chromecast,
        own: false,
      );
      expect((await client.get(Uri.parse(gone.url))).statusCode, 404);

      await serving.close();
      await expectLater(client.get(url), throwsA(isA<http.ClientException>()));
    });
  }

  test('a TV gets the stream itself only when it needs nothing', () async {
    final serving = CastServing(InternetAddress.loopbackIPv4);
    const plain = CastSource(url: 'https://cdn.example/a.m3u8');
    expect(serving.direct(plain, CastKind.chromecast), isTrue);
    for (final source in const [
      CastSource(url: 'https://cdn.example/a.m3u8', headers: {'referer': 'x'}),
      CastSource(url: 'http://127.0.0.1:8080/a.mp4'),
      CastSource(url: 'https://cdn.example/a.mkv'),
    ]) {
      expect(serving.direct(source, CastKind.chromecast), isFalse);
    }
    await serving.close();
  });

  test('sound is told to a TV as sound', () async {
    final serving = CastServing(InternetAddress.loopbackIPv4);
    addTearDown(serving.close);
    for (final (ending, type) in const [
      ('mp3', 'audio/mpeg'),
      ('ogg', 'audio/ogg'),
      ('flac', 'audio/flac'),
    ]) {
      final load = await serving.load(
        CastSource(url: 'https://cdn.example/one.$ending'),
        CastKind.chromecast,
        own: true,
      );
      expect(load.contentType, type);
    }
  });

  test('what a TV cannot play is told before trying', () {
    CastBlocker? of(CastSource source, [CastKind kind = CastKind.chromecast]) =>
        castBlocker(source, kind)?.$1;
    const mkv = CastSource(
      url: '/a/b.mkv',
      container: 'mkv',
      videoCodec: 'h264',
      pixelFormat: 'yuv420p',
      audioCodec: 'aac',
    );
    expect(of(mkv), isNull);
    expect(of(mkv, CastKind.airPlay), CastBlocker.container);
    expect(
      of(const CastSource(url: 'x', videoCodec: 'h264', pixelFormat: 'p010')),
      CastBlocker.videoCodec,
    );
    expect(
      of(const CastSource(url: 'x', videoCodec: 'hevc', pixelFormat: 'p010')),
      isNull,
    );
    const vp9 = CastSource(url: 'x', videoCodec: 'vp9', audioCodec: 'opus');
    expect(of(vp9), isNull);
    expect(of(vp9, CastKind.airPlay), CastBlocker.videoCodec);
    expect(
      of(const CastSource(url: 'x', audioCodec: 'dts')),
      CastBlocker.audioCodec,
    );
    expect(
      of(const CastSource(url: 'x', isTorrent: true)),
      CastBlocker.torrent,
    );
  });

  test('subtitles reach a Chromecast as WebVTT tracks and AirPlay inside the '
      'playlist', () async {
    final serving = CastServing(InternetAddress.loopbackIPv4);
    final source = CastSource(
      url: '${origin()}/show/index.m3u8',
      headers: const {'referer': 'r', 'cookie': 'c'},
      subtitles: [('English', '${origin()}/sub.srt')],
      subtitle: 0,
      duration: const Duration(minutes: 24),
    );

    final chromecast = await serving.load(
      source,
      CastKind.chromecast,
      own: false,
    );
    expect(chromecast.track, 0);
    final vtt = await client.get(Uri.parse(chromecast.tracks.single.url));
    expect(vtt.body, 'WEBVTT\n\n1\n00:00:01.500 --> 00:00:02.000\nHello\n');

    final airPlay = await serving.load(source, CastKind.airPlay, own: false);
    expect(airPlay.tracks, isEmpty);
    final master = (await client.get(Uri.parse(airPlay.url))).body;
    expect(master, contains('TYPE=SUBTITLES,GROUP-ID="cast",NAME="English"'));
    expect(master, contains('DEFAULT=YES'));
    final media = (await client.get(Uri.parse(last(master)))).body;
    expect(media, contains('#EXTINF:4,'));
    expect(media, isNot(contains('STREAM-INF')));
    final renditions = RegExp('URI="([^"]+)"').firstMatch(master)![1]!;
    final list = (await client.get(Uri.parse(renditions))).body;
    expect(list, contains('#EXTINF:1441.000,'));
    expect(
      (await client.get(Uri.parse(last(list)))).body,
      startsWith('WEBVTT'),
    );
    await serving.close();
  });

  test('a master playlist takes the subtitles itself', () {
    final master = addHlsSubtitles(
      '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,SUBTITLES="old"\nlow.m3u8\n'
          '#EXT-X-STREAM-INF:BANDWIDTH=2\nhigh.m3u8\n',
      'self',
      [('A "quoted" one', 'a.m3u8'), ('B', 'b.m3u8')],
      null,
    );
    expect(master, contains('NAME="A \'quoted\' one",DEFAULT=NO'));
    expect('SUBTITLES="cast"'.allMatches(master), hasLength(2));
    expect(master, isNot(contains('self')));
    expect(master, isNot(contains('old')));
  });

  test('the times of an SRT are as WebVTT wants them, however they were '
      'written', () {
    expect(
      toWebVtt(
        '1\n0:00:01,5 --> 0:00:02,250 X1:10 X2:20\nAt 0:00:09,000\n\n'
        '2\n01:02,000 --> 01:04.000\n{\\an8}Then\n',
      ),
      'WEBVTT\n\n1\n00:00:01.500 --> 00:00:02.250\nAt 0:00:09,000\n\n'
      '2\n00:01:02.000 --> 00:01:04.000\nThen\n',
    );
  });

  test('an ASS script becomes plain cues in order', () {
    const script = '''
[Script Info]
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:01:02.50,0:01:04.00,Default,,0,0,0,,{\\pos(1,2)}Later, <ok>\\Nthen
Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,First
Dialogue: 0,0:00:03.00,0:00:04.00,Default,,0,0,0,,{\\p1}m 0 0 l 1 1{\\p0}
''';
    expect(
      toWebVtt(script),
      'WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nFirst\n\n'
      '00:01:02.500 --> 00:01:04.000\nLater, &lt;ok>\nthen\n',
    );
  });

  test(
    'a downloaded transport stream is cut at key frames into a playlist',
    () async {
      final bytes = Uint8List.fromList([
        ..._stream(20),
        ..._stream(8, from: 500),
      ]);
      final file = File('${dir.path}/e.mp4')..writeAsBytesSync(bytes);
      final playlist = (await tsFilePlaylist(
        ReadableFile(file.path),
        const Duration(seconds: 28),
        'file.ts',
      ))!;

      final lengths = [
        for (final m in RegExp(r'#EXTINF:([\d.]+),').allMatches(playlist))
          double.parse(m[1]!),
      ];
      expect(lengths.reduce((a, b) => a + b), closeTo(28, 0.01));
      expect(lengths.first, 6);
      expect('#EXT-X-DISCONTINUITY'.allMatches(playlist), hasLength(1));
      var end = 0;
      for (final m in RegExp(
        r'#EXT-X-BYTERANGE:(\d+)@(\d+)',
      ).allMatches(playlist)) {
        final at = int.parse(m[2]!);
        expect(at, end);
        expect((bytes[at], bytes[at + 1] & 0x1F, bytes[at + 2]), (0x47, 0, 0));
        end = at + int.parse(m[1]!);
      }
      expect(end, bytes.length);
      expect(tsPlaylist(const [], 10, Duration.zero, 'x'), isNull);
    },
  );

  test('a load still at work when casting ends opens no server', () async {
    final serving = CastServing(InternetAddress.loopbackIPv4);
    await serving.close();
    await expectLater(
      serving.load(
        CastSource(url: '${origin()}/show/index.m3u8'),
        CastKind.airPlay,
        own: false,
      ),
      throwsA(isA<CastException>()),
    );
  });
}
