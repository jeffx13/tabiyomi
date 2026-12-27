import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/eval/javascript/epub_cache.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('epub_cache_'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<String> asText(Uint8List bytes) async {
    final text = String.fromCharCodes(bytes);
    if (text.startsWith('<')) throw const FormatException('no epub');
    return text;
  }

  test('neither a failed download nor one that is no book is kept', () async {
    var (status, body) = (404, 'nope');
    final client = MockClient((_) async => http.Response(body, status));
    Future<String> read() =>
        readEpub(client, dir, 'https://x.test/a.epub', null, asText);

    await expectLater(read(), throwsA(isA<HttpException>()));
    expect(dir.listSync(), isEmpty);

    (status, body) = (200, '<html>sign in</html>');
    await expectLater(read(), throwsFormatException);
    expect(dir.listSync(), isEmpty);

    body = 'book';
    expect(await read(), 'book');
  });

  test('a download is kept once, inside the folder', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('epub', 200);
    });
    const url = 'https://x.test/../../library/Book.epub';

    await readEpub(client, dir, url, null, asText);
    expect(await readEpub(client, dir, url, null, asText), 'epub');

    expect(calls, 1);
    final files = dir.listSync(recursive: true).whereType<File>().toList();
    expect(files, hasLength(1));
    expect(files.single.parent.path, dir.path);
  });

  test('sections of one name are told apart', () {
    expect(sectionNames(['Prologue', 'Part', 'Part', 'Part']), [
      'Prologue',
      'Part',
      'Part (2)',
      'Part (3)',
    ]);
  });
}
