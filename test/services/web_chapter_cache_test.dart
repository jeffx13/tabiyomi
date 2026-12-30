import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/services/chapter_cache.dart';
import 'package:mangayomi/services/get_html_content.dart';

import '../support/test_db.dart';
import '../support/test_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a kept chapter opens without its source', () async {
    final directory = useTestFolders();

    await openTestDb();
    ChapterCache().customCacheDir = Directory('${directory.path}/cache');
    addTearDown(() => ChapterCache().customCacheDir = null);

    final chapter = Chapter(id: 1, mangaId: 1, name: 'Chapter 1', url: '/1')
      ..manga.value = (Manga(
        source: 'Gone',
        author: '',
        artist: '',
        genre: const [],
        imageUrl: '',
        lang: 'en',
        link: '/novel',
        name: 'Novel',
        status: Status.ongoing,
        description: '',
        sourceId: null,
        itemType: ItemType.novel,
      )..id = 1);
    await ChapterCache().keepText(chapter, '<p>Once upon a time</p>');

    final container = ProviderContainer(retry: (_, _) => null);
    addTearDown(container.dispose);
    final (html, _) = await container.read(
      getHtmlContentProvider(chapter: chapter).future,
    );
    expect(html, '<p>Once upon a time</p>');

    textAtHand = (id: 1, text: '<p>Fresh from the source</p>');
    Future<String> asked() async => (await container.refresh(
      getHtmlContentProvider(chapter: chapter).future,
    )).$1;
    expect(await asked(), '<p>Fresh from the source</p>');
    expect(await asked(), '<p>Once upon a time</p>');
  });
}
