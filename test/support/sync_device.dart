import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/main.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/repositories/category_repository.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';
import 'package:mangayomi/services/sync_host/host_row.dart';
import 'package:mangayomi/services/sync_server.dart';
import 'package:mangayomi/utils/client_id.dart';

import 'test_paths.dart';

typedef SyncTransport = ({
  SyncPreference Function() preference,
  List<Override> Function(Isar db, int number) overrides,
});

class SyncDevices {
  SyncDevices(this.transport) {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final overrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        await Isar.initializeIsarCore(download: true);
      } finally {
        HttpOverrides.global = overrides;
      }
    });
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      directory = testFolder();
      _opened = 0;
    });
  }

  final SyncTransport transport;

  late Directory directory;
  var _opened = 0;

  Future<SyncDevice> add({int settingsAt = 100, int colour = 2}) async {
    final number = ++_opened;
    final db = await Isar.open(
      [
        MangaSchema,
        ChapterSchema,
        CategorySchema,
        DownloadSchema,
        HistorySchema,
        TrackSchema,
        UpdateSchema,
        VocabularyWordSchema,
        ReadingDaySchema,
        SettingsSchema,
        SourceSchema,
        ChangedPartSchema,
        SyncPreferenceSchema,
        HostRowSchema,
      ],
      directory: directory.path,
      name: 'device_${directory.path.hashCode}_$number',
    );
    db.writeTxnSync(() {
      db.settings.putSync(
        Settings()
          ..updatedAt = settingsAt
          ..flexSchemeColorIndex = colour
          ..cookiesList = [MCookie(host: 'a.example', cookie: 'b=c')]
          ..savedSearchesList = [SavedSearch(sourceId: 1, name: 's')]
          ..updateErrorsList = [UpdateError(mangaId: 1, name: 'T', error: 'e')]
          ..filterScanlatorList = [
            FilterScanlator(mangaId: 1, scanlators: ['G']),
          ],
      );
      db.syncPreferences.putSync(transport.preference());
    });
    final container = ProviderContainer(
      // No auto retry, it would run unexpectedly
      retry: (_, _) => null,
      overrides: transport.overrides(db, number),
    );
    addTearDown(() async {
      container.dispose();
      await db.close(deleteFromDisk: true);
    });
    return SyncDevice(db, container);
  }
}

class SyncDevice {
  SyncDevice(this.db, this.container);

  final Isar db;
  final ProviderContainer container;

  Future<bool> sync({bool download = false, bool upload = false}) {
    isar = db;
    return container
        .read(syncServerProvider(syncId: 1).notifier)
        .startSync(null, true, download: download, upload: upload);
  }

  Future<void> page(void Function(BookReaderOptions o) change) async {
    isar = db;
    container.read(bookReaderOptionsProvider.notifier)
      ..set(change)
      ..persist();
    await settingsRepository.update((_) {});
  }

  BookReaderOptions options() {
    isar = db;
    return container.read(bookReaderOptionsProvider);
  }

  SyncPreference get stored => db.syncPreferences.getSync(1)!;

  Synching get prefs {
    isar = db;
    return container.read(synchingProvider(syncId: 1).notifier);
  }

  int add(
    String link, {
    required int at,
    bool favorite = true,
    int chapters = 3,
    int readUpTo = 0,
    String lang = 'en',
  }) => db.writeTxnSync(() {
    final manga = Manga(
      source: 'Demo',
      author: '',
      artist: '',
      genre: const [],
      imageUrl: '',
      lang: lang,
      link: link,
      name: link,
      status: Status.ongoing,
      description: '',
      sourceId: null,
      favorite: favorite,
    );
    final id = db.mangas.putSync(
      manga
        ..clientId = generateClientId()
        ..updatedAt = at,
    );
    for (var i = 1; i <= chapters; i++) {
      db.chapters.putSync(
        Chapter(
            mangaId: id,
            name: 'Chapter $i',
            url: '$link/$i',
            isRead: i <= readUpTo,
            lastPageRead: i <= readUpTo ? '1' : '',
            updatedAt: at,
          )
          ..clientId = generateClientId()
          ..manga.value = manga,
      );
    }
    return id;
  });

  void addBook(
    String link, {
    required int at,
    required bool favorite,
    int readUpTo = 0,
  }) => db.writeTxnSync(() {
    final manga =
        Manga(
            source: 'local',
            author: '',
            artist: '',
            genre: const [],
            imageUrl: '',
            lang: '',
            link: link,
            name: link.split('/').last,
            status: Status.unknown,
            description: '',
            sourceId: null,
            isLocalArchive: true,
            itemType: ItemType.novel,
            favorite: favorite,
          )
          ..clientId = generateClientId()
          ..updatedAt = at;
    final id = db.mangas.putSync(manga);
    for (final volume in [1, 2]) {
      for (var i = 1; i <= 3; i++) {
        final read = volume == 2 && i <= readUpTo;
        db.chapters.putSync(
          Chapter(
              mangaId: id,
              name: 'Section $i',
              url: 'item$i',
              archivePath: '$link/Vol $volume.epub',
              isRead: read,
              lastPageRead: read ? '1' : '',
              updatedAt: at,
            )
            ..clientId = generateClientId()
            ..manga.value = manga,
        );
      }
    }
  });

  Future<void> remove(String link) async {
    isar = db;
    await mangaRepository.wipeMangas([title(link)]);
  }

  Future<void> clear() async {
    isar = db;
    await mangaRepository.wipeMangas(db.mangas.where().findAllSync());
    for (final category in db.categorys.where().findAllSync()) {
      await categoryRepository.remove(category);
    }
    await vocabularyRepository.delete(db.vocabularyWords.where().findAllSync());
  }

  void save(String word, {required int at}) => db.writeTxnSync(
    () => db.vocabularyWords.putSync(
      VocabularyWord(word: word, createdAt: at, updatedAt: at)
        ..clientId = generateClientId(),
    ),
  );

  Manga title(String link) =>
      db.mangas.filter().linkEqualTo(link).findFirstSync()!;

  int? id(String link) => title(link).clientId;

  void change(String link, void Function(Manga m) edit, {required int at}) {
    final row = title(link);
    edit(row);
    db.writeTxnSync(() => db.mangas.putSync(row..updatedAt = at));
  }

  void read(String link, int last, {required int at}) => db.writeTxnSync(() {
    final rows = db.chapters.where().mangaIdEqualToAnyIsRead(title(link).id);
    final chapters = rows.findAllSync()..sort((a, b) => a.id!.compareTo(b.id!));
    db.chapters.putAllSync([
      for (final c in chapters.take(last))
        c
          ..isRead = true
          ..lastPageRead = '1'
          ..updatedAt = at,
    ]);
  });

  void categorise(String name, int title, {int at = 100}) =>
      db.writeTxnSync(() {
        final id = db.categorys.putSync(
          Category(name: name, forItemType: ItemType.manga)
            ..clientId = generateClientId()
            ..updatedAt = at,
        );
        db.mangas.putSync(db.mangas.getSync(title)!..categories = [id]);
      });

  Map<String, int> library() => {
    for (final m in db.mangas.filter().favoriteEqualTo(true).findAllSync())
      m.link!: db.chapters.where().mangaIdIsReadEqualTo(m.id, true).countSync(),
  };

  List<String?> languages() =>
      [for (final m in db.mangas.where().findAllSync()) m.lang]..sort();

  Set<String?> inCategory(String name) {
    final id = db.categorys.filter().nameEqualTo(name).findFirstSync()!.id;
    return {
      for (final m in db.mangas.where().findAllSync())
        if (m.categories?.contains(id) ?? false) m.link,
    };
  }

  Settings get settings => db.settings.getSync(227)!;

  int? get colour => settings.flexSchemeColorIndex;

  void set(void Function(Settings s) change) => db.writeTxnSync(() {
    final changed = settings;
    change(changed);
    db.settings.putSync(changed);
  });
}
