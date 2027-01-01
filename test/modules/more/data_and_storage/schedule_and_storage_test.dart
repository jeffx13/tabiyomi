import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/auto_backup.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/pre_import_backup.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/storage_usage.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:path/path.dart' as p;

import '../../../support/test_db.dart';
import '../../../support/test_paths.dart';

void main() {
  late Directory directory;
  late ProviderContainer container;

  Future<void> save(Settings settings) =>
      isar.writeTxn(() => isar.settings.put(settings));

  setUp(() async {
    directory = useTestFolders();
    await openTestDb();
    await save(Settings());
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  test('a due backup is made and dated; a failed one waits an hour', () async {
    final folder = p.join(directory.path, 'backups');
    Settings due() => Settings()
      ..backupFrequency = 3
      ..autoBackupLocation = folder
      ..startDatebackup = 1;
    int made() =>
        Directory(folder)
            .listSync()
            .where((f) => f.path.endsWith('.backup'))
            .length;
    Future<void> check() async {
      await container.read(checkAndBackupProvider.future);
      await settingsRepository.update((_) {});
    }

    await save(due());
    container.listen(lastBackupProvider, (_, _) {});
    expect(await container.read(lastBackupProvider.future), isNull);

    final before = DateTime.now();
    await check();
    expect(made(), 1);
    expect(
      settingsRepository.current.startDatebackup,
      greaterThan(before.add(const Duration(hours: 23)).millisecondsSinceEpoch),
    );
    final last = await container.read(lastBackupProvider.future);
    expect(
      last!.written.difference(before).abs(),
      lessThan(const Duration(minutes: 1)),
    );
    expect(last.size, File(last.path).lengthSync());

    await save(due()..backupEncryptionEnabled = true);
    await check();
    expect(settingsRepository.current.startDatebackup, 1);
    await save(due());
    await check();
    expect(made(), 1);
  });

  test('storage is measured by part, and clearing the cache leaves the others '
      'alone', () async {
    void write(String path, int size) => File(p.join(directory.path, path))
      ..createSync(recursive: true)
      ..writeAsBytesSync(Uint8List(size));
    write('Tabiyomi/downloads/Manga/MangaDex (EN)/A/1.cbz', 1000);
    write('Tabiyomi/local/A book/a.epub', 200);
    write('Tabiyomi/imports/7/b.epub', 50);
    write('Tabiyomi/tmp/notes', 1);
    write('cache/source_books/a.epub', 1);
    write('cache/txt_books/a/a.epub', 7);
    write('support/skip_times/1-1.json', 9);
    write('cache/cacheimagemanga/page', 10);
    write('cache/cacheimagecover/cover', 5);
    write('tmp/archive_pages/live/a/1.jpg', 4);
    write('tabiyomi_page_tmp/shared.png', 2);
    write('Tabiyomi/databases/library', 3);
    write('support/dictionaries/words', 6);
    write('cache/subtitles_found/a.srt', 8);

    await IOOverrides.runZoned(() async {
      Future<StorageUsage> measured() =>
          container.refresh(storageUsageProvider.future);
      container.listen(storageUsageProvider, (_, _) {});
      final before = await measured();
      expect(before, (
        downloads: 1000,
        own: 250,
        cache: 46,
        library: 3,
        rest: 7,
        ownAreBooks: true,
      ));

      write('Tabiyomi/local/A comic/1.cbz', 100);
      final spoken = File(
        p.join(directory.path, 'cache', 'txt_books', 'a', 'a.epub'),
      );
      await clearCache(readingAloud: true);
      expect(spoken.existsSync(), isTrue);
      await clearCache(readingAloud: false);
      expect(spoken.existsSync(), isFalse);
      expect(await measured(), (
        downloads: 1000,
        own: 350,
        cache: 0,
        library: 3,
        rest: 7,
        ownAreBooks: false,
      ));
    }, getSystemTempDirectory: () => directory);
  });

  test('deleting every download takes leftovers only where the folder is the '
      "app's own", () async {
    File leftover(String root) =>
        File(p.join(root, 'Tabiyomi', 'downloads', 'Manga', 'Gone', '1.cbz'))
          ..createSync(recursive: true);
    final chosen = p.join(directory.path, 'chosen');
    final own = leftover(directory.path);
    final theirs = leftover(chosen);

    await save(Settings()..downloadLocation = chosen);
    await deleteAllDownloads();
    await save(Settings());
    await deleteAllDownloads();

    expect(theirs.existsSync(), isTrue);
    expect(own.existsSync(), isFalse);
  });

  test("a safety copy is found after the app's folder moved", () async {
    final copy = File(
      p.join(directory.path, 'support', 'pre_import_backup', 'a.backup'),
    )..createSync(recursive: true);
    await writeLastLibrarySnapshot(
      LibrarySafetySnapshot(
        backupPath: '/var/mobile/Old/pre_import_backup/a.backup',
        createdAt: 1,
        description: 'before',
      ),
    );

    final found = await container.read(lastLibrarySnapshotProvider.future);
    expect(p.equals(found.single.backupPath, copy.path), isTrue);
  });

  test("safety copies go to the app's own folder, three at most", () async {
    Future<String> copy(int at) async {
      final path = await createLibrarySafetyBackup();
      await writeLastLibrarySnapshot(
        LibrarySafetySnapshot(
          backupPath: path,
          createdAt: at,
          description: '$at',
        ),
      );
      return path;
    }

    final first = await copy(1);
    expect(p.isWithin(p.join(directory.path, 'support'), first), isTrue);
    await removeLibrarySnapshot(first);
    final oldest = await copy(2);
    for (var at = 3; at <= 5; at++) {
      await copy(at);
    }
    expect(File(first).existsSync() || File(oldest).existsSync(), isFalse);
    final kept = await container.read(lastLibrarySnapshotProvider.future);
    expect([for (final s in kept) s.createdAt], [5, 4, 3]);
  });
}
