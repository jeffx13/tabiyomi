import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/l10n/l10n_delegates.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/delete_source.dart';
import 'package:mangayomi/modules/more/data_and_storage/widgets/library_cleanup_rows.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart';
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

Future<void> _pumpRows(WidgetTester tester) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      builder: MessageHost.over,
      navigatorObservers: [BotToastNavigatorObserver()],
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: LibraryCleanupRows()),
    ),
  ),
);

Future<void> _remove(WidgetTester tester, bool Function() done) async {
  await tester.runAsync(() async {
    await tester.tap(find.text('Remove'));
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
    await tester.tap(find.byType(ShioriSwitchRow));
    await tester.pumpAndSettle();
    await _remove(tester, () => _titles().length == 1);

    expect(_titles(), {_anime});
    expect(_histories(), {_anime});
    expect(_filesLeft(files), _all);
  });

  for (final keepHistory in [true, false]) {
    final keepDownloads = !keepHistory;
    test(
      'removing a source ${keepHistory ? 'keeps the history' : 'keeps the '
                'downloads'} when only that is ticked',
      () async {
        final files = await _seed();
        final group = librarySourceGroups().firstWhere(
          (g) => g.sourceId == 1 && g.itemType == ItemType.manga,
        );

        await deleteSourceLibrary(
          mangaForGroup(group),
          group,
          keepHistory: keepHistory,
          keepDownloads: keepDownloads,
        );

        const others = {_local, _anime};
        expect(_titles(), others);
        expect(_histories(), keepHistory ? _all : others);
        expect(_downloads(), keepDownloads ? _all : others);
        expect(_filesLeft(files), keepDownloads ? _all : others);
      },
    );
  }

  testWidgets('clearing the local library takes the copies of what it '
      'forgets', (tester) async {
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
      ]),
    );
    final base = Platform.isIOS ? directory.path : '${directory.path}/Tabiyomi';
    File copy(int id) => File('$base/imports/$id/volume.cbz');
    for (final id in [1, 2]) {
      copy(id).createSync(recursive: true);
    }

    await _pumpRows(tester);
    await tester.tap(find.text('Local titles'));
    await tester.pumpAndSettle();
    await _remove(tester, () => !copy(1).existsSync());

    expect(_titles(), {2});
    expect(copy(1).existsSync(), isFalse);
    expect(copy(2).existsSync(), isTrue);
  });
}
