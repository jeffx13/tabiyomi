import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/core/navigation/app_navigator.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/widgets/library_dialogs.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/local_books/local_archive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/epub.dart';
import '../../support/picked_files.dart';
import '../../support/test_app.dart';
import '../../support/test_db.dart';
import '../../support/test_paths.dart';
import '../../support/titles.dart';
import '../../support/pump_until.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Isar db;

  setUp(() async {
    root = useTestFolders();
    db = await openTestDb();
  });

  test('a new anime title keeps its videos under its own id', () async {
    final picked = [
      for (final name in ['Episode 1.mp4', 'Episode 2.mp4'])
        File(p.join(root.path, 'tmp', name))
          ..createSync(recursive: true)
          ..writeAsBytesSync([0, 1, 2]),
    ];
    pickFiles([for (final f in picked) f.path]);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(
      importArchivesFromFileProvider(null, itemType: ItemType.anime).future,
    );

    final manga = db.mangas.filter().sourceEqualTo('archive').findAllSync();
    expect(manga, hasLength(1));
    final id = manga.single.id!;
    expect(id, isNot(Isar.autoIncrement));
    final chapters = db.chapters.filter().mangaIdEqualTo(id).findAllSync();
    expect(chapters, hasLength(2));
    for (final chapter in chapters) {
      expect(p.split(p.dirname(chapter.archivePath!)).last, '$id');
      expect(File(chapter.archivePath!).existsSync(), isTrue);
    }
  });

  test('an import gets a folder of its own, and what is added to its title '
      'goes there too', () async {
    final storage = (await StorageProvider().getDefaultDirectory())!.path;
    final left = File(p.join(storage, 'imports', '1', 'Kept.mp4'))
      ..createSync(recursive: true);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    Future<void> import(String name, Manga? into) async {
      final file = File(p.join(root.path, 'tmp', name))
        ..createSync(recursive: true)
        ..writeAsStringSync(name);
      pickFiles([file.path]);
      await container.read(
        importArchivesFromFileProvider(into, itemType: ItemType.anime).future,
      );
    }

    await import('One.mp4', null);
    final title = db.mangas.where().findFirstSync()!;
    await import('Two.mp4', title);
    expect(title.id, 1);
    expect(
      [
        for (final chapter in db.chapters.where().findAllSync())
          p.relative(chapter.archivePath!, from: p.join(storage, 'imports')),
      ],
      [p.join('2', 'One.mp4'), p.join('2', 'Two.mp4')],
    );
    expect(left.existsSync(), isTrue);
  });

  test("a title's files are found by their paths, not by its number, and one "
      'that another title uses stays', () async {
    final storage = (await StorageProvider().getDefaultDirectory())!.path;
    File copy(String path) =>
        File(p.join(storage, 'imports', path))..createSync(recursive: true);
    Manga title(int id) => testManga(
      id: id,
      name: 'Title $id',
      source: 'archive',
      isLocalArchive: true,
    );
    final titles = [
      for (final id in [39, 40, 41]) title(id),
    ];
    final first = copy('38/a.mp4'), leftover = copy('38/deleted.mp4');
    final second = copy('39/b.mp4');
    final both = copy('41/both.mp4'), third = copy('41/c.mp4');
    final elsewhere = File(p.join(root.path, 'imports', '40', 'mine.mp4'))
      ..createSync(recursive: true);
    db.writeTxnSync(() {
      db.mangas.putAllSync(titles);
      db.chapters.putAllSync([
        for (final (id, file) in [
          (39, first),
          (40, second),
          (40, both),
          (41, both),
          (41, third),
          (41, elsewhere),
        ])
          Chapter(mangaId: id, name: 'Chapter', archivePath: file.path),
      ]);
    });

    expect(deleteKeptCopies(await keptCopies([titles.first])), isTrue);
    expect(first.parent.existsSync(), isFalse);
    expect(leftover.existsSync(), isFalse);
    expect(second.existsSync(), isTrue);

    expect(deleteKeptCopies(await keptCopies([titles.last])), isTrue);
    expect(third.existsSync(), isFalse);
    expect([both, second, elsewhere].map((f) => f.existsSync()), [
      true,
      true,
      true,
    ]);

    db.writeTxnSync(() => db.mangas.deleteSync(41));
    db.writeTxnSync(
      () => db.chapters.filter().mangaIdEqualTo(41).deleteAllSync(),
    );
    expect(deleteKeptCopies(await keptCopies([titles[1]])), isTrue);
    expect(both.parent.existsSync() || second.existsSync(), isFalse);
    expect(await keptCopies(titles), isEmpty);
  });

  test('an import that fails leaves no empty title', () async {
    final there = File(p.join(root.path, 'tmp', 'Episode 1.mp4'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([0, 1, 2]);
    final gone = p.join(root.path, 'tmp', 'Episode 2.mp4');
    final container = ProviderContainer(retry: (_, _) => null);
    addTearDown(container.dispose);
    Future<int> titlesAfter(List<String> picked) async {
      pickFiles(picked);
      await expectLater(
        container.read(
          importArchivesFromFileProvider(null, itemType: ItemType.anime).future,
        ),
        throwsA(isA<FileSystemException>()),
      );
      container.invalidate(importArchivesFromFileProvider);
      return db.mangas.countSync();
    }

    final storage = (await StorageProvider().getDefaultDirectory())!.path;
    final imports = Directory(p.join(storage, 'imports'));
    final kept = File(p.join(imports.path, '1', 'Kept.mp4'))
      ..createSync(recursive: true);
    List<String> files() => [
      for (final file in imports.listSync(recursive: true).whereType<File>())
        p.basename(file.path),
    ];
    expect(await titlesAfter([gone]), 0);
    expect(files(), ['Kept.mp4']);
    expect(await titlesAfter([gone, there.path]), 1);
    expect(db.chapters.countSync(), 1);
    expect(files(), unorderedEquals(['Kept.mp4', 'Episode 1.mp4']));
    expect(kept.existsSync(), isTrue);
  });

  testWidgets('Import opens one book at once, and offers to open a single '
      'title of another kind', (tester) async {
    final epub = writeEpub(p.join(root.path, 'tmp', 'Voyage.epub'), 'Voyage');
    final video = File(p.join(root.path, 'tmp', 'Film.mp4'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([0, 1, 2]);
    final opened = <Object?>[];
    final router = GoRouter(
      navigatorKey: navigatorKey,
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold()),
        for (final path in ['/novelReaderView', '/animePlayerView'])
          GoRoute(
            path: path,
            builder: (_, state) {
              opened.add((path, state.extra));
              return const SizedBox();
            },
          ),
      ],
    );
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (_, widgetRef, _) {
            ref = widgetRef;
            return testRouterApp(router);
          },
        ),
      ),
    );

    Future<void> import(
      File file,
      ItemType itemType,
      bool Function() done,
    ) async {
      pickFiles([file.path]);
      await tester.runAsync(() async {
        unawaited(
          showImportLocalDialog(navigatorKey.currentContext!, ref, itemType),
        );
      });
      await pumpUntil(tester, done, what: '${p.basename(file.path)} imported');
      await tester.pumpAndSettle();
    }

    await import(epub, ItemType.novel, () => opened.isNotEmpty);
    final book = db.chapters.where().findFirstSync()!;
    expect(opened, [('/novelReaderView', book.id)]);
    router.pop();
    await tester.pumpAndSettle();

    final added = find.text('Added to the library');
    await import(video, ItemType.anime, () => added.evaluate().isNotEmpty);
    expect(opened, hasLength(1));
    expect(added, findsOne);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect('${opened.last}', contains('/animePlayerView'));
    await tester.pumpAndSettle(const Duration(seconds: 11));
    // Closed in real time, "Adding" needs one more turn to go away
    await tester.runAsync(() async {});
  });
}
