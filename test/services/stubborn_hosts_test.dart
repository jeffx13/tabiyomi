import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/services/download_manager/m3u8/models/ts_info.dart';
import 'package:mangayomi/services/download_manager/segment_download.dart';
import 'package:mangayomi/services/download_manager/video_download.dart';
import 'package:mangayomi/services/http/hls_proxy.dart';

const _length = 17 * 1024 * 1024;

int _byte(int at) => at * 31 % 199;

final _picture = [0x89, 0x50, 0x4E, 0x47, ...List.filled(120, 7)];
final _video = [
  for (var i = 0; i < 188 * 40; i++) i % 188 == 0 ? 0x47 : i % 70,
];

Future<(HttpServer, List<String?>)> _host({
  int most = _length,
  int end = _length,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final asked = <String?>[];
  server.listen((request) async {
    final response = request.response;
    final range = request.headers.value('range');
    asked.add(range);
    switch (request.uri.path) {
      case '/film.mp4':
        final match = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range ?? '');
        final from = int.parse(match?[1] ?? '0');
        if (match == null || from >= end) {
          response.statusCode = 403;
        } else {
          final to = [
            int.parse(match[2]!),
            from + most - 1,
            end - 1,
          ].reduce(min);
          response
            ..statusCode = 206
            ..headers.contentType = ContentType('video', 'mp4')
            ..headers.set('content-range', 'bytes $from-$to/$_length')
            ..contentLength = to - from + 1;
          for (var at = from; at <= to; at += 65536) {
            response.add([
              for (var i = at; i <= min(at + 65535, to); i++) _byte(i),
            ]);
          }
        }
      case '/stream.m3u8':
        response.write('#EXTM3U\n#EXTINF:4,\npart.ts\n#EXT-X-ENDLIST\n');
      case '/part.ts':
        response.add([..._picture, ..._video]);
      case '/noise.mp3':
        final noise = Random(1);
        response.add([for (var i = 0; i < 4096; i++) noise.nextInt(256)]);
      case '/gone.mp4':
        response.statusCode = 404;
      default:
        response
          ..headers.contentType = ContentType.html
          ..write('<html>no</html>');
    }
    await response.close();
  });
  return (server, asked);
}

void main() {
  late HlsProxyService proxy;
  setUp(() => proxy = HlsProxyService.at(InternetAddress.loopbackIPv4));
  tearDown(() => proxy.stop());

  test('a film its host gives only in parts is played whole', () async {
    final (host, asked) = await _host();
    final film = 'http://127.0.0.1:${host.port}/film.mp4';
    expect(proxy.goesThrough(film), isFalse);
    final way = (await proxy.wayTo(film, const {})).way!;
    expect(proxy.goesThrough(film), isTrue);

    asked.clear();
    final from = 9 * 1024 * 1024;
    final answer = await http.get(
      Uri.parse(way),
      headers: {'range': 'bytes=$from-'},
    );
    expect(answer.statusCode, 206);
    expect(
      answer.headers['content-range'],
      'bytes $from-${_length - 1}/$_length',
    );
    expect(answer.bodyBytes, hasLength(_length - from));
    expect(answer.bodyBytes.first, _byte(from));
    expect(answer.bodyBytes.last, _byte(_length - 1));
    expect(asked, ['bytes=$from-', 'bytes=$from-${from + 8388607}']);

    expect((await http.get(Uri.parse(way))).bodyBytes, hasLength(_length));
  });

  test('a player that hangs up ends the parts', () async {
    final (host, asked) = await _host();
    final way = (await proxy.wayTo(
      'http://127.0.0.1:${host.port}/film.mp4',
      const {},
    )).way!;
    asked.clear();
    final client = HttpClient();
    final answer = await (await client.getUrl(Uri.parse(way))).close();
    await answer.first;
    client.close(force: true);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(asked.length, lessThan(4));
  });

  test('a picture before a part of a stream is left out', () async {
    final (host, _) = await _host();
    final (:way, :refused) = await proxy.wayTo(
      'http://127.0.0.1:${host.port}/stream.m3u8',
      const {},
    );
    expect(refused, isNull);
    final list = await http.read(Uri.parse(way!));
    final part = await http.get(
      Uri.parse(RegExp(r'^http.*$', multiLine: true).firstMatch(list)![0]!),
      headers: {'range': 'bytes=0-'},
    );
    expect(part.bodyBytes, _video);
    expect(part.contentLength, _video.length);
  });

  test('a host that gives nothing says why', () async {
    final (host, _) = await _host();
    final at = 'http://127.0.0.1:${host.port}';
    expect(await proxy.wayTo('$at/gone.mp4', const {}), (
      way: null,
      refused: 'HTTP 404',
    ));
    expect(await proxy.wayTo('$at/page.mp4', const {}), (
      way: null,
      refused: 'HTML',
    ));
    expect(await proxy.wayTo('$at/noise.mp3', const {}), (
      way: null,
      refused: 'encrypted',
    ));
    await host.close(force: true);
    expect(await proxy.wayTo('$at/film.mp4', const {}), (
      way: null,
      refused: null,
    ));
    expect(proxy.goesThrough('$at/film.mp4'), isFalse);
  });

  test('a host that gives less than asked for leaves no holes, and what ends '
      'early is no finished download', () async {
    final dir = Directory.systemTemp.createTempSync('stubborn');
    addTearDown(() => dir.deleteSync(recursive: true));
    final client = http.Client();
    addTearDown(client.close);
    final port = ReceivePort();
    addTearDown(port.close);
    final film = File('${dir.path}/film.mp4');
    Future<void> save(HttpServer host) => downloadVideo(
      PageUrl('http://127.0.0.1:${host.port}/film.mp4', fileName: film.path),
      client,
      port.sendPort,
    );

    final (short, _) = await _host(end: 9 * 1024 * 1024);
    await expectLater(save(short), throwsA(isA<Exception>()));
    expect(film.existsSync(), isFalse);

    final (host, asked) = await _host(most: 5000000);
    await save(host);
    expect(asked.length, greaterThan(2));
    final bytes = film.readAsBytesSync();
    expect(bytes, hasLength(_length));
    for (var at = 0; at < _length; at += 4999) {
      if (bytes[at] != _byte(at)) fail('Byte $at is not its own');
    }
  });

  test('downloads get past both', () async {
    final (host, _) = await _host();
    final dir = Directory.systemTemp.createTempSync('stubborn');
    addTearDown(() => dir.deleteSync(recursive: true));
    final client = http.Client();
    addTearDown(client.close);
    final port = ReceivePort();
    addTearDown(port.close);
    final film = '${dir.path}/film.mp4';
    await downloadVideo(
      PageUrl('http://127.0.0.1:${host.port}/film.mp4', fileName: film),
      client,
      port.sendPort,
    );
    expect(File(film).lengthSync(), _length);

    await processM3u8Download(
      M3u8DownloadParams(
        segments: [TsInfo('TS_1', 'http://127.0.0.1:${host.port}/part.ts')],
        tempDir: dir.path,
        concurrentDownloads: 1,
        headers: null,
        itemType: ItemType.anime,
      ),
      port.sendPort,
      client,
    );
    expect(File('${dir.path}/TS_1.ts').readAsBytesSync(), _video);
  });
}
