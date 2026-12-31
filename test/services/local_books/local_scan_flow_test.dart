import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/book_annotation.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/modules/more/vocabulary/saved_word_actions.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/default_category.dart';
import 'package:mangayomi/services/local_books/file_scanner.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:mangayomi/services/local_books/local_directory_access.dart';
import 'package:mangayomi/services/local_books/local_folder_providers.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/local_titles.dart';
import 'package:mangayomi/services/local_books/scan_downloads.dart';
import 'package:mangayomi/services/local_books/scan_run.dart';
import 'package:mangayomi/services/local_books/scan_save.dart';
import 'package:mangayomi/services/local_books/scan_titles.dart';
import 'package:mangayomi/services/local_books/unreadable_books.dart';
import 'package:mangayomi/utils/extensions/manga_extensions.dart';
import 'package:path/path.dart' as p;

import '../../support/epub.dart';
import '../../support/picked_files.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';
import 'audio_files.dart';

File writeCbz(String path, List<int> page) => File(path)
  ..createSync(recursive: true)
  ..writeAsBytesSync(
    ZipEncoder().encode(Archive()..addFile(ArchiveFile.bytes('p1.png', page))),
  );

void main() {
  late Directory root;
  late Isar db;
  late ProviderContainer container;
  late Ref ref;
  final refProvider = Provider<Ref>((ref) => ref);

  setUp(() async {
    root = useTestFolders();
    db = await openTestDb();
    container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(localFoldersStateProvider, (_, _) {});
    ref = container.read(refProvider);
  });

  String addFolder(String dir) {
    final path = Directory(p.join(root.path, dir))..createSync(recursive: true);
    return container.read(localFoldersStateProvider.notifier).add(path.path);
  }

  List<Manga> titles() =>
      db.mangas.filter().isLocalArchiveEqualTo(true).findAllSync();

  List<Chapter> chaptersOf(Manga manga) =>
      db.chapters.filter().mangaIdEqualTo(manga.id).findAllSync();

  Manga added(Manga manga) => manga
    ..favorite = true
    ..updatedAt = DateTime.now().millisecondsSinceEpoch;

  test('a book is listed, not added, and a second scan adds nothing', () async {
    final folder = addFolder('Shelf');
    writeEpub(p.join(root.path, 'Shelf', 'Alpha.epub'), 'Alpha');

    await scanLocalFolders(ref);

    final found = titles();
    expect(found, hasLength(1), reason: 'the scan saves the title it finds');
    final alpha = found.single;
    expect(alpha.favorite, isNot(true), reason: 'it joins only when added');
    expect(alpha.itemType, ItemType.novel);
    expect(alpha.link, startsWith('$folder/'));
    final chapters = chaptersOf(alpha);
    expect(chapters, isNotEmpty);

    await scanLocalFolders(ref);

    expect(titles().map((m) => m.id), [alpha.id]);
    expect(chaptersOf(alpha), hasLength(chapters.length));
  });

  test('a book a restored library holds stays in it', () async {
    addFolder('Shelf');
    writeEpub(p.join(root.path, 'Shelf', 'Old.epub'), 'Old');
    await scanLocalFolders(ref);
    final id = titles().single.id!;
    db.writeTxnSync(
      () => db.mangas.putSync(
        db.mangas.getSync(id)!
          ..favorite = true
          ..updatedAt = 1,
      ),
    );

    await scanLocalFolders(ref);

    final kept = db.mangas.getSync(id)!;
    expect((kept.favorite, kept.updatedAt), (true, 1));
  });

  test('a replaced book keeps what was made on a chapter it dropped, on the '
      'chapter that now covers its place', () async {
    addFolder('Shelf');
    final path = p.join(root.path, 'Shelf', 'Gamma.epub');
    writeEpub(path, 'Gamma', chapters: const [1, 2, 3]);
    await scanLocalFolders(ref);
    final gamma = titles().single;
    final [_, second, third] = chaptersOf(gamma)
      ..sort((a, b) => a.number!.compareTo(b.number!));
    const highlight =
        '[{"id":"h","cfi":"epubcfi(/6/6!/4/2,/1:0,/1:4)","created":1,'
        '"updated":1}]';
    db.writeTxnSync(() {
      db.chapters.putSync(
        third
          ..annotations = highlight
          ..isBookmarked = true
          ..position = '{"cfi":"epubcfi(/6/6!/4/2)"}',
      );
      db.historys.putSync(
        History(
          mangaId: gamma.id,
          chapterId: third.id,
          itemType: gamma.itemType,
          date: '1',
        )..chapter.value = third,
      );
    });

    writeEpub(path, 'Gamma', chapters: const [1, 2, 3], listed: const [1, 2]);
    await scanLocalFolders(ref);

    expect(chaptersOf(gamma), hasLength(2));
    final kept = db.chapters.getSync(second.id!)!;
    expect(decodeAnnotations(kept.annotations).single.id, 'h');
    expect(kept.isBookmarked, isTrue);
    expect(kept.position, '{"cfi":"epubcfi(/6/6!/4/2)"}');
    final history = db.historys.where().findAllSync().single;
    history.chapter.loadSync();
    expect(
      (history.chapterId, history.chapter.value?.id),
      (second.id, second.id),
    );
  });

  test('a folder removed and added back under another name keeps its '
      'books, their place in the library and their progress', () async {
    final folder = addFolder('Books');
    writeEpub(p.join(root.path, 'Books', 'Beta.epub'), 'Beta');
    await scanLocalFolders(ref);
    final beta = titles().single;
    final first = chaptersOf(beta).first;
    db.writeTxnSync(() {
      db.mangas.putSync(added(beta));
      db.chapters.putSync(
        first
          ..isRead = true
          ..lastPageRead = '0.5',
      );
    });

    final folders = container.read(localFoldersStateProvider.notifier);
    folders.remove(folder);
    await scanLocalFolders(ref);

    expect(titles().map((m) => m.id), [beta.id], reason: 'its rows stay');

    expect(folders.add(p.join(root.path, 'Books')), folder);
    await scanLocalFolders(ref);

    expect(titles().map((m) => m.id), [beta.id], reason: 'the same title');
    expect(titles().single.link, startsWith('$folder/'));

    folders.set([
      LocalFolder(name: 'Novels', path: p.join(root.path, 'Books')),
    ]);
    await scanLocalFolders(ref);

    final kept = titles();
    expect(kept.map((m) => m.id), [beta.id], reason: 're-attached, not new');
    expect(kept.single.link, startsWith('Novels/'));
    expect(kept.single.favorite, isTrue);
    final read = db.chapters.getSync(first.id!)!;
    expect(read.isRead, isTrue);
    expect(read.lastPageRead, '0.5');
    expect(read.archivePath, startsWith('Novels/'));
  });

  test("a book moved in Files into the app's own folder keeps its title, and "
      'one copied there is another', () async {
    addFolder('Shelf');
    final own = (await getDefaultLocalFolder())!.path!;
    final dune = writeEpub(p.join(root.path, 'Shelf', 'Dune.epub'), 'Dune');
    final emma = writeEpub(p.join(root.path, 'Shelf', 'Emma.epub'), 'Emma');
    await scanLocalFolders(ref);
    Manga at(String link) => titles().singleWhere((m) => m.link == link);
    final id = at('Shelf/Dune.epub').id;
    final first = chaptersOf(at('Shelf/Dune.epub')).first;
    db.writeTxnSync(() => db.chapters.putSync(first..isRead = true));

    Directory(own).createSync(recursive: true);
    dune.renameSync(p.join(own, 'Dune.epub'));
    emma.copySync(p.join(own, 'Emma.epub'));
    await scanLocalFolders(ref);

    expect(titles(), hasLength(3));
    expect(at('local/Dune.epub').id, id);
    final read = db.chapters.getSync(first.id!)!;
    expect((read.isRead, read.archivePath), (true, 'local/Dune.epub'));
    expect(at('Shelf/Emma.epub').id, isNot(at('local/Emma.epub').id));
  });

  test('a book renamed in Files keeps its title and progress', () async {
    addFolder('Shelf');
    final file = writeEpub(p.join(root.path, 'Shelf', 'Dune.epub'), 'Dune');
    await scanLocalFolders(ref);
    final dune = titles().single;
    final first = chaptersOf(dune).first;
    db.writeTxnSync(() => db.chapters.putSync(first..isRead = true));

    file.renameSync(p.join(root.path, 'Shelf', 'Dune (2021).epub'));
    await scanLocalFolders(ref);

    expect(titles().map((m) => m.id), [dune.id]);
    expect(titles().single.link, 'Shelf/Dune (2021).epub');
    final read = db.chapters.getSync(first.id!)!;
    expect(read.isRead, isTrue);
    expect(read.archivePath, 'Shelf/Dune (2021).epub');
  });

  test(
    'a title folder renamed in Files keeps its title and progress',
    () async {
      addFolder('Shelf');
      for (final v in [1, 2]) {
        writeEpub(
          p.join(root.path, 'Shelf', 'Series', 'Volume $v.epub'),
          'V$v',
        );
      }
      await scanLocalFolders(ref);
      final series = titles().single;
      final first = chaptersOf(series).first;
      db.writeTxnSync(() => db.chapters.putSync(first..isRead = true));

      Directory(p.join(root.path, 'Shelf', 'Series'))
          .renameSync(p.join(root.path, 'Shelf', 'The Series'));
      await scanLocalFolders(ref);

      expect(titles().map((m) => m.id), [series.id]);
      expect(titles().single.link, 'Shelf/The Series');
      expect(titles().single.name, 'The Series');
      final read = db.chapters.getSync(first.id!)!;
      expect(read.isRead, isTrue);
      expect(read.archivePath, startsWith('Shelf/The Series/'));
    },
  );

  Manga secondRow(Manga manga) => Manga(
    source: 'local',
    author: '',
    artist: '',
    genre: [],
    imageUrl: '',
    lang: '',
    link: manga.link,
    name: manga.name,
    status: Status.unknown,
    description: '',
    isLocalArchive: true,
    itemType: manga.itemType,
    sourceId: null,
  );

  test('two rows of one book become the one in the library', () async {
    addFolder('Shelf');
    writeEpub(p.join(root.path, 'Shelf', 'Dune.epub'), 'Dune');
    await scanLocalFolders(ref);
    final synced = added(secondRow(titles().single));
    db.writeTxnSync(() => db.mangas.putSync(synced));

    await scanLocalFolders(ref);

    final kept = titles().single;
    expect(kept.id, synced.id, reason: 'the row nobody used goes');
    expect(chaptersOf(kept), hasLength(2), reason: 'the book is read into it');
  });

  test('a title that came by sync is told from one whose files went', () async {
    addFolder('Shelf');
    final book = writeEpub(p.join(root.path, 'Shelf', 'Dune.epub'), 'Dune');
    await scanLocalFolders(ref);
    final here = added(titles().single);
    final synced = added(secondRow(here)..link = 'Shelf/Emma.epub');
    db.writeTxnSync(() => db.mangas.putAllSync([here, synced]));
    book.deleteSync();

    await scanLocalFolders(ref);

    final report = container.read(localScanReportStateProvider);
    expect(report.missingIds, {here.id, synced.id});
    expect(report.elsewhereIds, {synced.id});
  });

  test('a name given in the app stays when the book, or the details.json '
      'beside it, is read again', () async {
    addFolder('Shelf');
    final path = p.join(root.path, 'Shelf', 'file_01.epub');
    writeEpub(path, 'Dune');
    final details = File(p.join(root.path, 'Shelf', 'Series', 'details.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync('{"title": "Emma", "author": "Jane Austen"}');
    writeEpub(p.join(root.path, 'Shelf', 'Series', '1.epub'), 'Volume 1');
    await scanLocalFolders(ref);
    final byName = {for (final m in titles()) m.name: m};
    expect(byName.keys, unorderedEquals(['Dune', 'Emma']));
    final [dune, emma] = [byName['Dune']!, byName['Emma']!];
    db.writeTxnSync(
      () => db.mangas.putAllSync([
        for (final m in [dune, emma]) added(m..name = 'Mine'),
      ]),
    );

    writeEpub(path, 'Dune', chapters: const [1, 2, 3]);
    await scanLocalFolders(ref);
    expect(titles().map((m) => m.name), ['Mine', 'Mine']);
    expect(chaptersOf(dune), hasLength(3));

    details
      ..writeAsStringSync('{"title": "Emma, annotated"}')
      ..setLastModifiedSync(DateTime.now().add(const Duration(minutes: 1)));
    await scanLocalFolders(ref);
    expect(db.mangas.getSync(emma.id!)!.name, 'Emma, annotated');
  });

  test('what is changed of a title while its book is read stays', () async {
    addFolder('Shelf');
    final path = p.join(root.path, 'Shelf', 'Dune.epub');
    writeEpub(path, 'Dune');
    await scanLocalFolders(ref);
    writeEpub(path, 'Dune', chapters: const [1, 2, 3]);

    final folders = container.read(localFoldersStateProvider);
    final saved = await SavedTitles.load(folders);
    final MapEntry(key: link, value: dune) = saved.mangas.entries.single;
    db.writeTxnSync(
      () => db.mangas.putSync(
        db.mangas.getSync(dune.id!)!
          ..name = 'Mine'
          ..genre = ['Desert'],
      ),
    );
    await saveTitle(
      ScanRun(
        ref,
        downloads: ScanDownloads(),
        books: UnreadableBooks(),
        lastMissing: const {},
        asked: false,
      ),
      TitlePlan(dune..author = 'Herbert', link)
        ..found.add((await foundFile(File(path), link, false))!),
      saved,
      folders,
    );

    final now = titles().single;
    expect((now.name, now.author), ('Mine', 'Herbert'));
    expect(now.genre, ['Desert']);
    expect(chaptersOf(now), hasLength(3));
  });

  test('a second row someone read stays, off the Local page', () async {
    addFolder('Shelf');
    writeEpub(p.join(root.path, 'Shelf', 'Dune.epub'), 'Dune');
    await scanLocalFolders(ref);
    final read = titles().single..lastRead = 1;
    final synced = added(secondRow(read));
    db.writeTxnSync(() => db.mangas.putAllSync([read, synced]));

    await scanLocalFolders(ref);

    expect(titles(), hasLength(2), reason: 'its progress is kept');
    final report = container.read(localScanReportStateProvider);
    expect(report.unlistedIds, {read.id});
  });

  test('a manga waits for volume 1 in iCloud to take its cover', () async {
    addFolder('Comics');
    final saga = p.join(root.path, 'Comics', 'Saga');
    final one = writeCbz(p.join(saga, 'Vol 1.cbz'), [1, 1, 1]);
    writeCbz(p.join(saga, 'Vol 2.cbz'), [2, 2, 2]);
    LocalDirectoryAccess.notDownloaded.add(one.path);
    addTearDown(() => LocalDirectoryAccess.notDownloaded.remove(one.path));

    await scanLocalFolders(ref);
    final title = titles().single;
    expect(title.customCoverImage, isNull, reason: 'not the page of volume 2');

    LocalDirectoryAccess.notDownloaded.remove(one.path);
    await scanLocalFolders(ref);
    expect(db.mangas.getSync(title.id!)!.customCoverImage, [1, 1, 1]);
  });

  test('a text file replaced by one with more in front keeps every mark, '
      'place and word with its chapter', () async {
    addFolder('Shelf');
    final file = File(p.join(root.path, 'Shelf', 'Novel.txt'));
    const chapters = 'Chapter 1\nFirst.\nChapter 2\nSecond.\nChapter 3\nThird.';
    file.writeAsStringSync(chapters);
    await scanLocalFolders(ref);
    final novel = titles().single;
    final second = chaptersOf(novel).singleWhere((c) => c.name == 'Chapter 2');
    expect(second.url, 's1');
    const cfi = 'epubcfi(/6/4!/4/2,/1:0,/1:4)';
    db.writeTxnSync(() {
      db.chapters.putSync(
        second
          ..isRead = true
          ..position = '{"cfi":"$cfi","section":"s1","spoken":{"section":"s1"}}'
          ..annotations =
              '[{"id":"h","cfi":"$cfi","sectionId":"s1","created":1,'
              '"updated":1}]',
      );
      db.vocabularyWords.putSync(
        VocabularyWord(
          word: 'second',
          source: 'local',
          link: novel.link,
          chapterUrl: 's1',
          archivePath: second.archivePath,
          cfi: cfi,
          createdAt: 1,
          updatedAt: 1,
        ),
      );
    });

    file.writeAsStringSync('About this book.\nMore about it.\n$chapters');
    await scanLocalFolders(ref);

    final rows = chaptersOf(novel)
      ..sort((a, b) => a.number!.compareTo(b.number!));
    expect(rows.map((c) => (c.name, c.url)), [
      ('Novel', 's0'),
      ('Chapter 1', 's1'),
      ('Chapter 2', 's2'),
      ('Chapter 3', 's3'),
    ]);
    final kept = rows[2];
    expect((kept.id, kept.isRead), (second.id, true));
    expect(rows.where((c) => c.isRead ?? false), hasLength(1));
    const now = 'epubcfi(/6/6!/4/2,/1:0,/1:4)';
    expect(jsonDecode(kept.position!), {
      'cfi': now,
      'section': 's2',
      'spoken': {'section': 's2'},
    });
    final highlight = decodeAnnotations(kept.annotations).single;
    expect(
      (highlight.cfi, highlight.sectionId, highlight.updated),
      (now, 's2', 1),
    );
    final word = db.vocabularyWords.where().findFirstSync()!;
    expect((word.chapterUrl, word.cfi, word.updatedAt), ('s2', now, 1));
  });

  for (final (what, before, after, was, now) in [
    (
      'a corrected name',
      'Chapter 1\nA.\nChapter 2\nB.\nChapter 3\nC.',
      'Preface\nP.\nChapter 1\nA.\nChapter 2: Rain\nB.\nChapter 3\nC.',
      's1',
      's2',
    ),
    (
      'names that each volume repeats',
      'Volume 1\nA.\nChapter 1\nB.\nVolume 2\nC.\nChapter 1\nD.',
      'Preface\nP.\nVolume 1\nA.\nChapter 1\nB.\nVolume 2\nC.\n'
          'Chapter 1\nD.\nVolume 3\nE.\nChapter 1\nF.',
      's3',
      's4',
    ),
  ]) {
    test('a text file moved on under $what keeps the chapter read', () async {
      addFolder('Shelf');
      final file = File(p.join(root.path, 'Shelf', 'Novel.txt'))
        ..writeAsStringSync(before);
      await scanLocalFolders(ref);
      final novel = titles().single;
      final read = chaptersOf(novel).singleWhere((c) => c.url == was);
      db.writeTxnSync(() => db.chapters.putSync(read..isRead = true));

      file.writeAsStringSync(after);
      await scanLocalFolders(ref);

      expect(
        [
          for (final c in chaptersOf(novel))
            if (c.isRead ?? false) (c.id, c.url),
        ],
        [(read.id, now)],
      );
    });
  }

  test('a saved word follows its book and its file through a rename', () async {
    addFolder('Shelf');
    final series = p.join(root.path, 'Shelf', 'Series');
    writeEpub(p.join(series, 'Volume 1.epub'), 'V1');
    final two = writeEpub(p.join(series, 'Volume 2.epub'), 'V2');
    await scanLocalFolders(ref);
    final title = titles().single;
    final chapter = chaptersOf(title)
        .firstWhere((c) => c.archivePath!.endsWith('Volume 2.epub'));
    db.writeTxnSync(
      () => db.vocabularyWords.putSync(
        VocabularyWord(
          word: 'w',
          source: 'local',
          link: title.link,
          chapterUrl: chapter.url,
          archivePath: chapter.archivePath,
          createdAt: 1,
          updatedAt: 1,
        ),
      ),
    );
    VocabularyWord word() => db.vocabularyWords.where().findFirstSync()!;

    two.renameSync(p.join(series, 'Volume 2 (fixed).epub'));
    await scanLocalFolders(ref);

    expect(word().archivePath, 'Shelf/Series/Volume 2 (fixed).epub');
    expect(word().updatedAt, greaterThan(1));
    expect(whereFound(word()).$2?.id, chapter.id);

    Directory(series).renameSync(p.join(root.path, 'Shelf', 'The Series'));
    await scanLocalFolders(ref);

    expect(word().link, 'Shelf/The Series');
    expect(word().archivePath, startsWith('Shelf/The Series/'));
    expect(whereFound(word()).$2?.id, chapter.id);
  });

  test("a comic's own cover follows its first volume, and a chosen one "
      'stays', () async {
    addFolder('Comics');
    final saga = p.join(root.path, 'Comics', 'Saga');
    writeCbz(p.join(saga, 'Vol 2.cbz'), [2, 2, 2]);
    final alone = File(p.join(root.path, 'Comics', 'Alone.cbz'));
    writeCbz(alone.path, [5, 5, 5]);
    await scanLocalFolders(ref);
    Manga named(String name) => titles().singleWhere((m) => m.name == name);
    List<int>? cover(String name) => named(name).customCoverImage;
    expect(cover('Saga'), [2, 2, 2]);

    final one = writeCbz(p.join(saga, 'Vol 1.cbz'), [1, 1, 1]);
    writeCbz(alone.path, [6, 6, 6, 6]);
    await scanLocalFolders(ref);
    expect(cover('Saga'), [1, 1, 1]);
    expect(cover('Alone'), [6, 6, 6, 6]);

    writeCbz(one.path, [3, 3, 3, 3]);
    await scanLocalFolders(ref);
    expect(cover('Saga'), [3, 3, 3, 3]);

    db.writeTxnSync(
      () => db.mangas.putSync(
        named('Saga')
          ..customCoverImage = [9]
          ..coverStamp = null,
      ),
    );
    writeCbz(one.path, [4, 4, 4, 4, 4]);
    await scanLocalFolders(ref);
    expect(cover('Saga'), [9]);
  });

  test('a copy of a book is a title of its own', () async {
    addFolder('Shelf');
    final file = writeEpub(p.join(root.path, 'Shelf', 'Dune.epub'), 'Dune');
    await scanLocalFolders(ref);

    file
        .copySync(p.join(root.path, 'Shelf', 'Dune copy.epub'))
        .setLastModifiedSync(file.lastModifiedSync());
    await scanLocalFolders(ref);

    expect(titles(), hasLength(2));
  });

  test('a book renamed with a copy made alongside starts over', () async {
    addFolder('Shelf');
    final file = writeEpub(p.join(root.path, 'Shelf', 'Dune.epub'), 'Dune');
    await scanLocalFolders(ref);
    final dune = titles().single;

    final modified = file.lastModifiedSync();
    file
        .renameSync(p.join(root.path, 'Shelf', 'Dune (2021).epub'))
        .copySync(p.join(root.path, 'Shelf', 'Dune copy.epub'))
        .setLastModifiedSync(modified);
    await scanLocalFolders(ref);

    expect(titles(), hasLength(3), reason: 'which one was renamed is unclear');
    expect(db.mangas.getSync(dune.id!)!.link, 'Shelf/Dune.epub');
  });

  test('a copy of a book a scan missed does not take its place', () async {
    addFolder('Shelf');
    final file = writeEpub(p.join(root.path, 'Shelf', 'Dune.epub'), 'Dune');
    await scanLocalFolders(ref);
    final dune = titles().single;

    final modified = file.lastModifiedSync();
    final away = file.renameSync(p.join(root.path, 'Dune.epub'));
    await scanLocalFolders(ref);
    away
        .renameSync(p.join(root.path, 'Shelf', 'Dune.epub'))
        .copySync(p.join(root.path, 'Shelf', 'Dune copy.epub'))
        .setLastModifiedSync(modified);
    await scanLocalFolders(ref);

    expect(titles(), hasLength(2));
    expect(db.mangas.getSync(dune.id!)!.link, 'Shelf/Dune.epub');
  });

  test(
    'a manga whose chapter folder was emptied is reported missing',
    () async {
      addFolder('Comics');
      final page = File(p.join(root.path, 'Comics', 'Saga', 'One', 'p1.png'))
        ..createSync(recursive: true)
        ..writeAsBytesSync(image.encodePng(image.Image(width: 4, height: 4)));
      await scanLocalFolders(ref);
      final id = db.mangas.where().findFirstSync()!.id!;

      page.deleteSync();
      await scanLocalFolders(ref);
      expect(container.read(localScanReportStateProvider).missingIds, {id});
    },
  );

  test('a library book whose file is gone stays, reported missing', () async {
    addFolder('Library');
    final file = writeEpub(p.join(root.path, 'Library', 'Gamma.epub'), 'Gamma');
    await scanLocalFolders(ref);
    final gamma = titles().single;
    db.writeTxnSync(() => db.mangas.putSync(added(gamma)));

    file.deleteSync();
    await scanLocalFolders(ref);
    await scanLocalFolders(ref);

    expect(titles().map((m) => m.id), [gamma.id]);
    expect(chaptersOf(gamma), isNotEmpty, reason: 'progress is kept');
    expect(
      container.read(localScanReportStateProvider).missingIds,
      contains(gamma.id),
    );
  });

  test('a book outside the library that two scans miss leaves', () async {
    addFolder('Pile');
    final file = writeEpub(p.join(root.path, 'Pile', 'Delta.epub'), 'Delta');
    await scanLocalFolders(ref);
    expect(titles(), hasLength(1));

    final listed = container.listen(
      localListedProvider(ItemType.novel),
      (_, _) {},
    );
    Future<List<String?>> onPage() async {
      await container.read(localTitlesProvider(ItemType.novel).future);
      return [for (final m in listed.read().requireValue) m.name];
    }

    file.deleteSync();
    await scanLocalFolders(ref);
    expect(titles(), hasLength(1), reason: 'one miss is not enough');
    expect(await onPage(), ['Delta'], reason: 'nor to leave the Local page');
    await scanLocalFolders(ref);
    expect(titles(), isEmpty);
  });

  test('Open in puts the book in the books folder and adds it', () async {
    final opened = writeEpub(
      p.join(root.path, 'tmp', 'Opened', 'x', 'Epsilon.epub'),
      'Epsilon',
    );
    final shelf = Category(name: 'Shelf', forItemType: ItemType.novel);
    db.writeTxnSync(() => db.categorys.putSync(shelf));
    await settingsRepository.update(
      (s) => setDefaultCategoryId(s, ItemType.novel, shelf.id),
    );

    final result = await importIntoBooksFolder(ref, [opened.path]);

    expect(result.unreadable, isEmpty);
    expect(result.titles, hasLength(1));
    final title = result.titles.single;
    expect(title.favorite, isTrue);
    expect(title.categories, [shelf.id], reason: 'the one chosen for books');
    final books = (await getDefaultLocalFolder())!.path!;
    expect(File(p.join(books, 'Epsilon.epub')).existsSync(), isTrue);
    expect(titles().map((m) => m.id), [title.id]);
    expect(chaptersOf(title), isNotEmpty);
  });

  test('Open in of a book a folder holds adds that title, no copy', () async {
    addFolder('Shelf');
    final book = writeEpub(p.join(root.path, 'Shelf', 'Dune.epub'), 'Dune');
    await scanLocalFolders(ref);
    final dune = titles().single;
    final inbox = Directory(p.join(root.path, 'tmp', 'Opened'))
      ..createSync(recursive: true);
    final opened = book.copySync(p.join(inbox.path, 'Dune.epub'));

    final result = await importIntoBooksFolder(ref, [opened.path]);

    expect(result.titles.map((m) => m.id), [dune.id]);
    expect(result.alreadyThere, ['Dune.epub']);
    expect(db.mangas.getSync(dune.id!)!.favorite, isTrue);
    final books = (await getDefaultLocalFolder())!.path!;
    expect(File(p.join(books, 'Dune.epub')).existsSync(), isFalse);
    expect(opened.existsSync(), isFalse, reason: "iOS's copy is let go");
    expect(titles(), hasLength(1));
  });

  File writeMp3(String path, [List<List<int>> frames = const []]) =>
      File(p.join(root.path, path))
        ..createSync(recursive: true)
        ..writeAsBytesSync([
          if (frames.isNotEmpty) ...id3(frames),
          ...mp3Frames(),
        ]);

  List<int> track(int number) => frame('TRCK', latinText('$number'));

  List<String?> inOrder(Manga manga) => [
    for (final c in db.mangas.getSync(manga.id!)!.getChapterListForReading())
      c.name,
  ];

  test('a folder of audio is one title, in the order of its tracks', () async {
    addFolder('Audio');
    writeMp3('Audio/Tagged/Outro.mp3', [track(3)]);
    writeMp3('Audio/Tagged/Zebra.mp3', [track(1)]);
    writeMp3('Audio/Tagged/Apple.mp3', [track(2)]);
    writeMp3('Audio/Untagged/Part 10.mp3', [track(1)]);
    writeMp3('Audio/Untagged/Part 2.mp3');
    File(p.join(root.path, 'Audio', 'Solo.m4b'))
        .writeAsBytesSync(m4a(title: 'Solo'));

    await scanLocalFolders(ref);

    final byName = {for (final m in titles()) m.name: m};
    expect(byName.keys, unorderedEquals(['Tagged', 'Untagged', 'Solo']));
    expect(byName.values.map((m) => m.itemType).toSet(), {ItemType.anime});
    expect(inOrder(byName['Tagged']!), ['Zebra', 'Apple', 'Outro']);
    expect(inOrder(byName['Untagged']!), ['Part 2', 'Part 10']);
    expect(chaptersOf(byName['Solo']!), hasLength(1));

    writeMp3('Audio/Tagged/Encore.mp3', [track(4)]);
    writeMp3('Audio/Untagged/Part 1.mp3');
    await scanLocalFolders(ref);

    expect(inOrder(byName['Tagged']!), ['Zebra', 'Apple', 'Outro', 'Encore']);
    expect(inOrder(byName['Untagged']!), ['Part 1', 'Part 2', 'Part 10']);
    expect(titles(), hasLength(3));
  });

  test('a file taken out of a title leaves no chapter behind, unless it was '
      'heard', () async {
    addFolder('Audio');
    final files = [
      for (var i = 1; i <= 4; i++) writeMp3('Audio/Voyage/Part $i.mp3'),
    ];
    await scanLocalFolders(ref);
    final voyage = titles().single;
    final heard = chaptersOf(voyage).singleWhere((c) => c.name == 'Part 2');
    db.writeTxnSync(() => db.chapters.putSync(heard..isRead = true));

    files[1].deleteSync();
    files[2].deleteSync();
    await scanLocalFolders(ref);

    expect(inOrder(voyage), ['Part 1', 'Part 2', 'Part 4']);
  });

  test('files added to a title go beside its others', () async {
    addFolder('Audio');
    writeMp3('Audio/Voyage/Part 1.mp3');
    await scanLocalFolders(ref);
    final voyage = titles().single;
    final picked = writeMp3('tmp/Part 2.mp3');

    final result = await container.read(
      importArchivesFromFileProvider(
        voyage,
        itemType: voyage.itemType,
        picked: [PickedTestFile(picked.path)],
      ).future,
    );

    expect(result.titles.map((m) => m.id), [voyage.id]);
    expect(inOrder(voyage), ['Part 1', 'Part 2']);
    expect(
      File(p.join(root.path, 'Audio', 'Voyage', 'Part 2.mp3')).existsSync(),
      isTrue,
    );
  });

  test('volumes named as a title of another kind get a folder of their own, '
      'and one that cannot be read is named', () async {
    File volume(int n) =>
        File(p.join(root.path, 'tmp', 'Opened', '$n', 'Saga $n.cbz'));
    final novel = await importIntoBooksFolder(ref, [
      for (final n in [1, 2])
        writeEpub(
          p.join(root.path, 'tmp', 'Opened', '$n', 'Saga $n.epub'),
          'Saga $n',
        ).path,
    ], series: 'Saga');
    for (final n in [1, 2, 3]) {
      writeCbz(volume(n).path, [n]);
    }
    volume(2).writeAsBytesSync([1, 2, 3]);

    final comic = await importIntoBooksFolder(ref, [
      for (final n in [1, 2, 3]) volume(n).path,
    ], series: 'Saga');

    expect(comic.unreadable, ['Saga 2.cbz']);
    expect(comic.titles.single.id, isNot(novel.titles.single.id));
    expect(comic.titles.single.itemType, ItemType.manga);
    expect(
      chaptersOf(comic.titles.single).map((c) => c.name),
      unorderedEquals(['Saga 1', 'Saga 3']),
    );
    expect(chaptersOf(novel.titles.single), hasLength(4));
  });

  List<int> picture(int red, int blue) => image.encodePng(
    image.Image(width: 8, height: 12)..clear(image.ColorRgb8(red, 0, blue)),
  );

  test('an audiobook takes its title, author, cover and more from the file, '
      'a cover.jpg of its folder first', () async {
    addFolder('Audio');
    File file(String path) =>
        File(p.join(root.path, 'Audio', path))..createSync(recursive: true);
    file('file_01.m4b').writeAsBytesSync(
      m4a(
        title: 'The Voyage',
        artist: 'A Narrator',
        albumArtist: 'Ada Reader',
        description: 'A long way round.',
        cover: picture(255, 0),
        seconds: 4000,
      ),
    );
    file('Folder/1.m4b').writeAsBytesSync(
      m4a(album: 'The Return', artist: 'Ada Reader', cover: picture(255, 0)),
    );
    file('Folder/cover.png').writeAsBytesSync(picture(0, 255));

    await scanLocalFolders(ref);

    final byName = {for (final m in titles()) m.name: m};
    final voyage = byName['The Voyage']!;
    expect(voyage.author, 'Ada Reader');
    expect(voyage.description, 'A long way round.');
    expect(voyage.coverStamp, startsWith('epub:'));
    expect(chaptersOf(voyage).single.duration, '4000000');
    expect(chaptersOf(voyage).single.name, 'file_01');
    expect(byName['The Return']!.coverStamp, startsWith('folder:'));

    db.writeTxnSync(
      () => db.mangas.putSync(db.mangas.getSync(voyage.id!)!..name = 'Mine'),
    );
    file('file_01.m4b').writeAsBytesSync(m4a(title: 'Retagged', sound: 64));
    await scanLocalFolders(ref);
    expect(db.mangas.getSync(voyage.id!)!.name, 'Mine');
  });

  test('audio files opened at once can be one title', () async {
    final paths = [
      for (final number in [2, 1])
        writeMp3('tmp/Opened/x$number/0$number.mp3', [track(number)]).path,
    ];

    final result = await importIntoBooksFolder(ref, paths, series: 'The Sea');

    expect(result.unreadable, isEmpty);
    final title = result.titles.single;
    expect((title.name, title.itemType), ('The Sea', ItemType.anime));
    expect(inOrder(title), ['01', '02']);
  });
}
