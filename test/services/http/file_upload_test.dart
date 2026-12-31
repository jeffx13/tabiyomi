import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/dart_http_client.dart';
import 'package:mangayomi/services/http/file_upload.dart';

import '../../support/test_paths.dart';

void main() {
  const limit = Duration(milliseconds: 400);
  const length = 24 << 20;
  late File file;

  setUp(() {
    file = File('${testFolder().path}/book');
    file.openSync(mode: FileMode.write)
      ..truncateSync(length)
      ..closeSync();
  });

  Future<int> put(Future<void> Function(HttpRequest request) answer) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(answer, onError: (_) {});
    final client = createDartHttpClient(
      timeout: limit,
      connectTimeout: const Duration(seconds: 2),
    );
    addTearDown(() async {
      client.close();
      await server.close(force: true);
    });
    final url = Uri.parse('http://127.0.0.1:${server.port}/');
    final response = await client.send(FileUpload('PUT', url, file, length));
    return response.statusCode;
  }

  test('one that takes longer than the limit goes on while it moves', () async {
    final watch = Stopwatch()..start();
    var got = 0;
    final status = await put((request) async {
      await for (final bytes in request) {
        if (got >> 22 != (got += bytes.length) >> 22) {
          await Future<void>.delayed(limit ~/ 4);
        }
      }
      await request.response.close();
    });
    expect((status, got), (200, length));
    expect(watch.elapsed, greaterThan(limit));
  });

  test('one that stands still is given up, and lets go of the file', () async {
    await expectLater(
      put((request) async => request.listen(null).pause()),
      throwsA(isA<TimeoutException>()),
    );
    file.deleteSync();
  });
}
