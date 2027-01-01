import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/delete_source.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/pre_import_backup.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/sign_ins_change.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/library_cleanup_rows.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/source_management_tiles.dart';
import 'package:mangayomi/modules/more/statistics/statistics_provider.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/source_repository.dart';
import 'package:mangayomi/services/downloaded_chapter.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shiori/shiori.dart';

import '../../../support/test_db.dart';
import '../../../support/test_paths.dart';
import '../../../support/titles.dart';

const _inLibrary = 1, _browsed = 2, _local = 3, _anime = 4;
const _all = {_inLibrary, _browsed, _local, _anime};

Future<Map<int, File>> _seed() async {
  final titles = [
    testManga(id: _inLibrary, name: 'Kept', sourceId: 1),
    testManga(id: _browsed, name: 'Browsed', sourceId: 1, favorite: false),
    testManga(
      id: _local,
      name: 'Local',
      source: 'local',
      favorite: false,
      isLocalArchive: true,
    ),
    testManga(id: _anime, name: 'Show', sourceId: 1, itemType: ItemType.anime),
  ];
  final files = <int, File>{};
  for (final manga in titles) {
    final chapter = Chapter(id: manga.id, mangaId: manga.id, name: 'Chapter 1')
      ..manga.value = manga;
    isar.writeTxnSync(() {
      isar.mangas.putSync(manga);
      isar.chapters.putSync(chapter);
      isar.historys.putSync(
        History(
          itemType: manga.itemType,
          chapterId: chapter.id,
          mangaId: manga.id,
          date: '1',
        ),
      );
      isar.downloads.putSync(
        Download(
          id: chapter.id,
          succeeded: 1,
          failed: 0,
          total: 1,
          isDownload: true,
          isStartDownload: true,
        )..chapter.value = chapter,
      );
    });
    final folder = await StorageProvider().getMangaMainDirectory(chapter);
    files[manga.id!] = File(
      p.join(folder!.path, downloadNames(chapter).files.first),
    )..createSync(recursive: true);
  }
  return files;
}

Set<int> _titles() => isar.mangas.where().idProperty().findAllSync().toSet();
Set<int> _histories() =>
    isar.historys.where().findAllSync().map((h) => h.mangaId!).toSet();
Set<int> _downloads() =>
    isar.downloads.where().idProperty().findAllSync().nonNulls.toSet();
Set<int> _filesLeft(Map<int, File> files) => {
  for (final MapEntry(:key, :value) in files.entries)
    if (value.existsSync()) key,
};

Future<void> _pumpRows(
  WidgetTester tester, [
  Widget rows = const LibraryCleanupRows(),
]) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      builder: MessageHost.over,
      navigatorObservers: [BotToastNavigatorObserver()],
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: rows),
    ),
  ),
);

Future<void> _remove(
  WidgetTester tester,
  bool Function() done, {
  String button = 'Remove',
}) async {
  await tester.runAsync(() async {
    await tester.tap(find.text(button));
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  });
  BotToast.cleanAll();
  await tester.pumpAndSettle();
}

void main() {
  late Directory directory;

  setUp(() async {
    directory = useTestFolders();
    await openTestDb();
  });

  testWidgets('cleaning the database removes only what was browsed', (
    tester,
  ) async {
    final files = (await tester.runAsync(_seed))!;
    await _pumpRows(tester);
    await tester.tap(find.text('Titles outside the library'));
    await tester.pumpAndSettle();
    await _remove(tester, () => !_titles().contains(_browsed));

    const left = {_inLibrary, _local, _anime};
    expect(_titles(), left);
    expect(_histories(), left);
    expect(_downloads(), left);
    expect(_filesLeft(files), left);
  });

  testWidgets('clearing the library removes the ticked kinds, and leaves the '
      'downloads when asked to', (tester) async {
    final files = (await tester.runAsync(_seed))!;
    await _pumpRows(tester);
    await tester.tap(find.text('The library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manga'));
    await tester.pump();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove 1 title and its history?'), findsOneWidget);
    expect(
      find.text('2 titles you only opened before go too, with their history.'),
      findsOneWidget,
    );
    await tester.tap(find.byType(ShioriSwitchRow));
    await tester.pumpAndSettle();
    await _remove(tester, () => _titles().length == 1);

    expect(_titles(), {_anime});
    expect(_histories(), {_anime});
    expect(_filesLeft(files), _all);

    final copy = (await tester.runAsync(
      () => ProviderScope.containerOf(
        tester.element(find.byType(LibraryCleanupRows)),
      ).read(lastLibrarySnapshotProvider.future),
    ))!.single;
    expect(copy.description, contains('3 titles removed'));
    expect(File(copy.backupPath).existsSync(), isTrue);
  });

  test('a source goes with its history and downloads, the time spent on its '
      'titles stays', () async {
    final files = await _seed();
    await historyRepository.addTime(_inLibrary, 40);
    await historyRepository.addTime(_browsed, 2);
    final group = librarySourceGroups().firstWhere(
      (g) => g.sourceId == 1 && g.itemType == ItemType.manga,
    );
    final extension = Source(id: 1, name: 'A', itemType: ItemType.manga)
      ..isAdded = true
      ..sourceCode = 'code';
    await sourceRepository.save(extension);
    await deleteSourceTitles(
      group,
      ProviderContainer.test(),
      extension: extension,
    );

    const others = {_local, _anime};
    expect(_titles(), others);
    expect(_histories(), others);
    expect(_downloads(), others);
    expect(_filesLeft(files), others);
    expect(sourceRepository.getAdded(), isEmpty);
    expect(await readingSeconds(ItemType.manga), 42);
    expect(await readingSeconds(ItemType.manga, inLibrary: true), 0);
    expect(await readingSeconds(ItemType.anime), 0);

    final again = testManga(id: 9, name: 'Kept', sourceId: 1);
    final chapter = Chapter(id: 9, mangaId: 9, name: 'Chapter 1');
    isar.writeTxnSync(() {
      isar.mangas.putSync(again);
      isar.chapters.putSync(chapter..manga.value = again);
    });
    expect(await readingSeconds(ItemType.manga), 42);
    await historyRepository.readNow(again, chapter, seconds: 3);
    expect(await readingSeconds(ItemType.manga), 45);
    await mangaRepository.wipeMangas([again]);
    expect(await readingSeconds(ItemType.manga), 45);
  });

  testWidgets('a source deleted with its extension signs out of its site, '
      'until rolled back', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.runAsync(() async {
      await _seed();
      await sourceRepository.save(
        Source(
            id: 1,
            name: 'Demo',
            baseUrl: 'https://demo.example',
            itemType: ItemType.manga,
          )
          ..isAdded = true
          ..sourceCode = 'code',
      );
      await settingsRepository.update(
        (s) => s.cookiesList = [
          MCookie(host: 'demo.example', cookie: 'session=1'),
        ],
      );
    });
    await _pumpRows(tester, const DeleteSourceTile());
    await tester.tap(find.text('Delete a source and its titles'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manga · 2'));
    await tester.pumpAndSettle();
    await _remove(
      tester,
      () => find.textContaining('from Demo').evaluate().isNotEmpty,
      button: 'Delete',
    );
    expect(_titles(), {_local, _anime});

    await tester.runAsync(() async {
      expect(settingsRepository.current.cookiesList, isEmpty);
      final copy = (await ProviderContainer.test().read(
        lastLibrarySnapshotProvider.future,
      )).single;
      await (await SignInsChange.of(copy.backupPath))!.undo();
      expect(
        settingsRepository.current.cookiesList!.single.cookie,
        'session=1',
      );
    });
  });

  test('titles without an address keep the time spent on each', () async {
    Manga torrent(int id, {int? clientId}) => testManga(
      id: id,
      name: 'Torrent',
      source: 'torrent',
      link: '',
      lang: '',
      itemType: ItemType.anime,
      isLocalArchive: true,
    )..clientId = clientId;
    Future<Manga> watch(Manga title, int seconds) async {
      final file = Chapter(id: title.id, mangaId: title.id, name: 'File');
      isar.writeTxnSync(() {
        isar.mangas.putSync(title);
        isar.chapters.putSync(file..manga.value = title);
      });
      await historyRepository.readNow(title, file, seconds: seconds);
      return title;
    }

    final watched = [await watch(torrent(1), 120), await watch(torrent(2), 30)];
    await createLibrarySafetyBackup();
    final ownId = mangaRepository.getById(1).clientId;
    await mangaRepository.wipeMangas(watched);
    expect(await readingSeconds(ItemType.anime), 150);

    await watch(torrent(3), 1);
    expect(historyRepository.findFirstByMangaId(3)!.readingTimeSeconds, 1);
    expect(await readingSeconds(ItemType.anime), 151);

    isar.writeTxnSync(() {
      isar.mangas.putSync(torrent(1, clientId: ownId));
      isar.historys.putSync(
        History(
          itemType: ItemType.anime,
          chapterId: 1,
          mangaId: 1,
          date: '1',
          readingTimeSeconds: 120,
        ),
      );
    });
    expect(await readingSeconds(ItemType.anime), 151);
  });

  testWidgets('imported files stay for a rollback unless they are to go', (
    tester,
  ) async {
    final base = Platform.isIOS ? directory.path : '${directory.path}/Tabiyomi';
    final copy = File('$base/imports/1/video.mkv');
    void imported() {
      copy.createSync(recursive: true);
      isar.writeTxnSync(() {
        isar.mangas.putSync(
          testManga(
            id: 1,
            source: 'archive',
            link: '',
            itemType: ItemType.anime,
            isLocalArchive: true,
          ),
        );
        isar.chapters.putSync(
          Chapter(mangaId: 1, name: 'Video', archivePath: copy.path),
        );
      });
    }

    await _pumpRows(tester);
    for (final keep in [true, false]) {
      imported();
      await tester.tap(find.text('The library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anime'));
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('Remove'));
        for (
          var i = 0;
          i < 200 && find.byType(ShioriSwitchRow).evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 20));
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
      await tester.pumpAndSettle();
      final files = find.text(
        'Also delete their downloaded and imported files',
      );
      expect(files, findsOneWidget);
      if (!keep) await tester.tap(files);
      await tester.pumpAndSettle();
      await _remove(
        tester,
        () => _titles().isEmpty && copy.existsSync() == keep,
      );
      expect(copy.existsSync(), keep);
    }
  });

  testWidgets('clearing the local library takes the copies of what it '
      'forgets only when told', (tester) async {
    isar.writeTxnSync(
      () => isar.mangas.putAllSync([
        for (final (id, source) in [(1, 'archive'), (2, 'local')])
          testManga(
            id: id,
            name: 'Title $id',
            source: source,
            link: 'Books/$id',
            isLocalArchive: true,
          ),
        testManga(
          id: 3,
          name: 'Title 3',
          source: 'local',
          link: 'Books/3',
          favorite: false,
          isLocalArchive: true,
        ),
      ]),
    );
    final base = Platform.isIOS ? directory.path : '${directory.path}/Tabiyomi';
    File copy(int id) => File('$base/imports/$id/volume.cbz');
    isar.writeTxnSync(() {
      for (final id in [1, 2]) {
        copy(id).createSync(recursive: true);
        isar.chapters.putSync(
          Chapter(mangaId: id, name: 'Volume', archivePath: copy(id).path),
        );
      }
    });

    await _pumpRows(tester);
    await tester.tap(find.text('Local titles'));
    await tester.pumpAndSettle();
    expect(find.text('Remove 2 titles from the library?'), findsOneWidget);
    expect(
      tester.widget<ShioriSwitchRow>(find.byType(ShioriSwitchRow)).value,
      isFalse,
    );
    await tester.tap(find.text('Also delete the files'));
    await tester.pump();
    await _remove(tester, () => !copy(1).existsSync());

    expect(_titles(), {2, 3});
    expect(copy(1).existsSync(), isFalse);
    expect(copy(2).existsSync(), isTrue);
  });
}
