import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/services/torrent_server.dart';

import '../support/test_db.dart';

void main() {
  const hash = '0123456789abcdef0123456789abcdef01234567';

  test('a torrent has one hash, however it is written', () {
    const own = '4c811ca573a16a00f742512f58900609b2de4190';
    for (final (written, read) in [
      (own, own),
      ('  ${own.toUpperCase()}  ', own),
      (
        'JSCBJJTTSFWQB52CKEXVRQAGBGZNYQMQ',
        '4c8414a673916d00f742512f58c00609b2dc4190',
      ),
      ('', ''),
      ('short', 'short'),
    ]) {
      expect(MTorrentServer.normalizeInfoHash(written), read);
    }
  });

  test('a 200 reply with a hex infohash is accepted', () {
    expect(parseInfohash(200, '$hash\n'), hash);
  });

  test('an error reply surfaces its message instead of becoming the hash', () {
    expect(
      () => parseInfohash(400, '{"error":"Invalid torrent file"}'),
      throwsA(predicate((e) => '$e'.contains('Invalid torrent file'))),
    );
  });

  test('a 200 reply that is not a hash is refused', () {
    expect(() => parseInfohash(200, 'nope'), throwsException);
  });

  test('a failed reply throws its first line, not its body', () {
    expect(requireOkReply(200, '#EXTM3U'), '#EXTM3U');
    expect(
      () => requireOkReply(500, 'metadata failed\nstack'),
      throwsA(predicate((e) => '$e'.contains('metadata failed'))),
    );
    expect(
      () => requireOkReply(404, '<html>Not Found</html>'),
      throwsA(predicate((e) => '$e'.contains('(404)'))),
    );
  });

  group('of the torrents of an episode', () {
    String magnet(String hash) => 'magnet:?xt=urn:btih:$hash';

    Future<void> engine({String? alive}) async {
      await openTestDb();
      // The test binding answers every request itself
      final blocked = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = blocked);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        final greeting = request.uri.path == '/';
        final found =
            alive != null &&
            request.uri.queryParameters['magnet'] == magnet(alive);
        request.response
          ..statusCode = greeting || found ? 200 : 504
          ..write(
            greeting
                ? 'Torrent server is running'
                : found
                ? '#EXTM3U\n#EXTINF:-1,Show 1.mkv\n'
                      'http://127.0.0.1:${server.port}/torrent/stream'
                      '?infohash=$alive&filename=Show 1.mkv\n'
                : '',
          )
          ..close();
      });
      await settingsRepository.update((s) => s.btServerPort = server.port);
    }

    test('one without peers is left out', () async {
      final alive = hash.replaceAll('0', 'f');
      await engine(alive: alive);

      final (videos, hashes) = await MTorrentServer().playlistsOf([
        magnet(hash),
        magnet(alive),
      ]);

      expect(videos.single.quality, 'Show 1.mkv');
      expect(hashes, [alive]);
    });

    test('nobody answers for any: they timed out, and say so', () async {
      await engine();

      await expectLater(
        MTorrentServer().playlistsOf([magnet(hash), magnet(hash)]),
        throwsA(
          isA<SourceFailure>()
              .having(
                (e) => '$e',
                'words',
                'No peers answered for this torrent',
              )
              .having((e) => e.problem, 'problem', SourceProblem.timedOut),
        ),
      );
    });
  });

  test('only the torrent server\'s own greeting counts as running', () {
    expect(
      isTorrentServerGreeting(200, 'Torrent server is running - Optimized'),
      isTrue,
    );
    expect(isTorrentServerGreeting(200, '<html>dev server</html>'), isFalse);
    expect(isTorrentServerGreeting(404, 'Torrent server is running'), isFalse);
  });

  test('a file\'s share on this device is read from the torrent list', () {
    const body =
        '{"Torrents":[{"ActivePeers":4,"Files":{"OnDisk":['
        '{"FileName":"Show/1.mkv","BytesDownloaded":50,"FileSizeBytes":200}]}}]}';
    expect(parseTorrentProgress(body, 'Show/1.mkv'), (peers: 4, done: 0.25));
    expect(parseTorrentProgress(body, 'Show/2.mkv'), (peers: 4, done: 0.0));
    expect(parseTorrentProgress('{"Torrents":[]}', 'Show/1.mkv'), isNull);
  });
}
