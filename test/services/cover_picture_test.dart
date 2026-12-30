import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:mangayomi/eval/interface.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/cover_picture.dart';
import 'package:mangayomi/services/http/image_download.dart';

import '../support/no_waits.dart';
import '../support/test_db.dart';
import '../support/test_paths.dart';
import '../support/web_answers.dart';

class _Signing implements ExtensionService, PictureSource {
  @override
  Future<Uint8List> getCover(String url, FetchPicture fetch) async {
    final file = await fetch('$url?signed', headers: const {'Key': 'secret'});
    return Uint8List.fromList(file.reversed.toList());
  }

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test("a source has a hand in its own covers, and in no one else's", () async {
    useTestFolders();
    final db = await openTestDb();
    Source source(int id, SourceCodeLanguage language) => Source()
      ..id = id
      ..name = language.name
      ..lang = 'en'
      ..isAdded = true
      ..sourceCode = 'code'
      ..itemType = ItemType.manga
      ..sourceCodeLanguage = language;
    db.writeTxnSync(
      () => db.sources.putAllSync([
        source(1, SourceCodeLanguage.aidoku),
        source(2, SourceCodeLanguage.mihon),
      ]),
    );
    createExtensionService = (_, _) => _Signing();
    addTearDown(() => createExtensionService = getExtensionService);
    final asked = <(String, String?)>[];
    answerWeb((request) async {
      asked.add(('${request.url}', request.headers['Key']));
      return Response('abc', 200);
    });

    Future<String> coverOf(Manga manga) async {
      final file = await withoutWaits(
        fullCover(manga, headers: const {}).getNetworkImageData,
      );
      return utf8.decode(file!);
    }

    Manga title(int source, String url) => Manga(
      name: 'Title',
      author: null,
      artist: null,
      genre: const [],
      imageUrl: url,
      lang: 'en',
      link: '/t',
      source: source == 1 ? 'aidoku' : 'mihon',
      sourceId: source,
      status: Status.ongoing,
      description: null,
    );

    expect(await coverOf(title(1, 'https://own.test/1')), 'cba');
    expect(await coverOf(title(2, 'https://other.test/2')), 'abc');
    expect(
      await coverOf(
        title(1, 'https://own.test/3')
          ..customCoverFromTracker = 'https://tracker.test/3',
      ),
      'abc',
    );
    expect(asked, [
      ('https://own.test/1?signed', 'secret'),
      ('https://other.test/2', null),
      ('https://tracker.test/3', null),
    ]);
  });
}
