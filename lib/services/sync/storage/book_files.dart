import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/providers/sync_progress_provider.dart';
import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/repositories/chapter_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/services/local_books/file_scanner.dart';
import 'package:mangayomi/services/local_books/local_directory_resolver.dart';
import 'package:mangayomi/services/local_books/local_folders.dart';
import 'package:mangayomi/services/local_books/local_identity.dart'
    show relativeKey;
import 'package:mangayomi/services/local_books/local_titles.dart';
import 'package:mangayomi/services/local_books/open_rules.dart';
import 'package:mangayomi/services/sync/storage/book_shelf.dart';
import 'package:mangayomi/services/sync/storage/storage_providers.dart';
import 'package:mangayomi/services/sync/storage/storage_sync.dart';
import 'package:mangayomi/services/sync/storage/sync_storage.dart';
import 'package:mangayomi/services/sync/sync_transport.dart';
import 'package:mangayomi/services/sync_server.dart';
import 'package:mangayomi/utils/connectivity.dart';
import 'package:mangayomi/utils/log/logger.dart';
import 'package:path/path.dart' as p;

class LibraryBook {
  const LibraryBook({
    required this.path,
    required this.stored,
    required this.title,
    required this.mangaId,
  });

  final String path;

  final String stored;
  final String title;
  final int mangaId;
}

class StoredBook {
  const StoredBook(this.path, this.size, {this.book, this.away = false});

  final String path;
  final int size;

  final LibraryBook? book;

  final bool away;
}

class BookFilesState {
  const BookFilesState({
    this.lying = const {},
    this.problem,
    this.waiting = false,
  });

  final Map<String, int> lying;

  final String? problem;

  final bool waiting;

  static const away = 'away';

  int get size => lying.values.fold(0, (sum, size) => sum + size);
}

final bookFilesProvider = NotifierProvider<BookFiles, BookFilesState>(
  BookFiles.new,
);

class BookFiles extends Notifier<BookFilesState> {
  @override
  BookFilesState build() {
    final storage = ref.watch(
      synchingProvider(syncId: 1).select((p) => (p.storage, p.server)),
    );
    if (storage.$1 != null) unawaited(_load());
    return const BookFilesState();
  }

  Future<void> _load() async {
    try {
      final kept = await ref.read(syncStorageStoreProvider.future);
      if (ref.mounted) _show(kept.store);
    } catch (error) {
      AppLogger.log('book files: $error', logLevel: LogLevel.warning);
    }
  }

  void _show(dynamic store, {String? problem, bool waiting = false}) =>
      state = BookFilesState(
        lying: BookShelf.lyingIn(store),
        problem: problem,
        waiting: waiting,
      );

  Future<BookShelf> _shelf() async => BookShelf(
    await ref.read(syncStorageProvider.future),
    (await ref.read(syncStorageStoreProvider.future)).store,
  );

  Future<void> outdate() async => (await _shelf()).outdate();

  Future<void> afterSync(StorageSync sync, SyncProgress progress) async {
    final books = libraryBooks();
    final prefs = ref.read(synchingProvider(syncId: 1));
    final putting = prefs.booksToo == true;
    if (books.isEmpty && !putting) return;
    final kept = await ref.read(syncStorageStoreProvider.future);
    final shelf = BookShelf(sync.storage, kept.store);
    try {
      if (!shelf.looked) await shelf.look();
      var waiting = false;
      StorageRefused? refused;
      if (putting) {
        final here = await _filesHere(books);
        waiting =
            prefs.booksWifiOnly != false &&
            !isUnmetered(await Connectivity().checkConnectivity());
        if (!waiting &&
            await shelf.putUp(
              here,
              onFound: progress.addTotal,
              onSent: () => progress.addDone(1),
              onRefused: (one) => refused ??= one,
            )) {
          await sync.announce();
        }
      }
      if (ref.mounted) {
        _show(
          kept.store,
          waiting: waiting,
          problem: refused == null ? null : problemOf(refused!),
        );
      }
    } catch (error, stack) {
      AppLogger.log('book files: $error\n$stack', logLevel: LogLevel.warning);
      if (ref.mounted) _show(kept.store, problem: problemOf(error));
    }
  }

  static String problemOf(Object error) => switch (error) {
    StorageRefused() => error.problem.name,
    SyncHostUnreachable() => BookFilesState.away,
    _ => StorageProblem.other.name,
  };

  Future<void> look() async {
    final shelf = await _shelf();
    await shelf.look();
    if (ref.mounted) _show(shelf.store);
  }

  Future<void> remove(List<String> paths) =>
      ref.read(syncServerProvider(syncId: 1).notifier).alone(() async {
        final shelf = await _shelf();
        for (final path in paths) {
          await shelf.remove(path);
        }
        if (ref.mounted) _show(shelf.store);
        await (await openStorageSync(ref)).announce();
      });

  Future<StoredBook?> awayBook(String archivePath) async {
    if (ref.read(synchingProvider(syncId: 1)).storage == null ||
        !BookShelf.holds(archivePath)) {
      return null;
    }
    final folders = await getAllLocalFolders();
    final stored = localVirtualPathFromStoredPath(archivePath, folders);
    if (isOutsideFolders(stored)) return null;
    final path = relativeKey(stored);
    if (!BookShelf.isInside(path) || await _isHere(stored)) return null;
    final kept = await ref.read(syncStorageStoreProvider.future);
    final size = BookShelf.lyingIn(kept.store)[path];
    if (size == null) return null;
    return StoredBook(
      path,
      size,
      away: true,
      book: LibraryBook(path: path, stored: stored, title: '', mangaId: 0),
    );
  }

  Future<void> fetch(
    StoredBook book, {
    void Function(int got, int? total)? onProgress,
    Future<void>? cancel,
    bool scan = true,
  }) async {
    final shelf = await _shelf();
    await shelf.fetch(
      book.path,
      File(await _placeFor(book.book!.stored)),
      onProgress: onProgress,
      cancel: cancel,
    );
    if (scan) await ref.read(localScanProvider)();
    if (ref.mounted) _show(shelf.store);
  }

  static Future<String> _placeFor(String stored) async {
    final parts = stored.split('/');
    final folders = await getAllLocalFolders();
    final folder =
        folders.where((f) => f.name == parts.first).firstOrNull ??
        (await getBooksFolder())!;
    final dir = await resolveLocalDirectoryPath(
      folder.path!,
      logContext: 'bookFiles',
    );
    return p.joinAll([dir.path, ...parts.skip(1)]);
  }

  static Future<bool> _isHere(String stored) async {
    final path = await resolveLocalArchivePath(stored);
    // iCloud Drive names an offloaded file .name.icloud
    return await File(path).exists() ||
        await File(p.join(p.dirname(path), '.${p.basename(path)}.icloud'))
            .exists();
  }

  static Future<Map<String, File>> _filesHere(
    Map<String, LibraryBook> books,
  ) async {
    final here = <String, File>{};
    for (final book in books.values) {
      final file = File(await resolveLocalArchivePath(book.stored));
      if (await file.exists()) here[book.path] = file;
    }
    return here;
  }

  static Map<String, LibraryBook> libraryBooks() {
    final books = <String, LibraryBook>{};
    for (final manga in mangaRepository.getLocalByItemType(ItemType.novel)) {
      if (manga.favorite != true) continue;
      for (final chapter in chapterRepository.getAllByMangaId(manga.id)) {
        final stored = chapter.archivePath ?? '';
        if (stored.isEmpty ||
            isOutsideFolders(stored) ||
            !BookShelf.holds(stored)) {
          continue;
        }
        final path = relativeKey(stored.replaceAll(r'\', '/'));
        if (!BookShelf.isInside(path)) continue;
        books.putIfAbsent(
          path,
          () => LibraryBook(
            path: path,
            stored: stored.replaceAll(r'\', '/'),
            title: manga.name ?? '',
            mangaId: manga.id!,
          ),
        );
      }
    }
    return books;
  }
}

final storedBooksProvider = FutureProvider.autoDispose<List<StoredBook>>((
  ref,
) async {
  final lying = ref.watch(bookFilesProvider.select((s) => s.lying));
  ref.watch(localScanReportStateProvider);
  ref.watch(localTitlesProvider(ItemType.novel));
  final books = BookFiles.libraryBooks();
  final found = <StoredBook>[];
  for (final MapEntry(key: path, value: size) in lying.entries) {
    final book = books[path];
    found.add(
      StoredBook(
        path,
        size,
        book: book,
        away: book != null && !await BookFiles._isHere(book.stored),
      ),
    );
  }
  return found
    ..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
});

final booksAwayProvider = Provider<Set<int>>(
  (ref) => ref.watch(bookFilesProvider.select((s) => s.lying.isEmpty))
      ? const {}
      : {
          for (final book
              in ref.watch(storedBooksProvider).asData?.value ??
                  const <StoredBook>[])
            if (book.away) book.book!.mangaId,
        },
);
