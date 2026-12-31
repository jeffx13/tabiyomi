import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/changed.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';
import 'package:mangayomi/models/release_plan.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/tracker_ids.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/modules/more/statistics/statistics_provider.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/history_repository.dart';
import 'package:mangayomi/repositories/manga_merge.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:mangayomi/repositories/track_repository.dart';
import 'package:mangayomi/services/sync/pulled_places.dart';
import 'package:mangayomi/services/sync_host/sync_host_providers.dart';
import 'package:mangayomi/utils/client_id.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';

import '../../support/sync_device.dart';

class _WatchedEngine extends SyncEngine {
  _WatchedEngine(super.store, this.onRequest);

  final void Function(int number) onRequest;
  var _requests = 0;

  @override
  Map<String, dynamic> handle(Object? request) {
    onRequest(++_requests);
    return super.handle(request);
  }
}

void main() {
  late SyncEngine host;
  var hostDown = false;
  final devices = SyncDevices((
    preference: () => SyncPreference(
      syncId: 1,
      server: SyncPreference.thisDeviceHost,
      syncOn: true,
    ),
    overrides: (_, _) => [
      syncHostEngineProvider.overrideWith(
        (ref) async => hostDown ? throw const SocketException('down') : host,
      ),
    ],
  ));

  setUp(() {
    host = SyncEngine(MemorySyncStore());
    hostDown = false;
  });

  final today = DateTime.now().millisecondsSinceEpoch;

  test('a new device takes the library, the places and the settings', () async {
    final phone = await devices.add(settingsAt: 100, colour: 7);
    phone.add('/series', at: 100, favorite: true, readUpTo: 2);
    expect(await phone.sync(), isTrue);

    final tablet = await devices.add(settingsAt: today);
    tablet.add('/series', at: today, favorite: false, readUpTo: 0);
    expect(await tablet.sync(), isTrue);
    expect(tablet.library(), {'/series': 2});
    expect(tablet.colour, 7);

    expect(await phone.sync(), isTrue);
    expect(phone.library(), {'/series': 2});
    expect(phone.colour, 7);
  });

  test('a place moved on by another device is offered with its name, and '
      'where the title went', () async {
    final phone = await devices.add(settingsAt: 100);
    final tablet = await devices.add(settingsAt: 100);
    phone.add('/series', at: 100, favorite: true);
    expect(await phone.sync(), isTrue);
    expect(await tablet.sync(), isTrue);

    void turn(SyncDevice on, String name, String page) {
      isar = on.db;
      final chapter = on.db.chapters
          .filter()
          .nameEqualTo(name)
          .findFirstSync()!;
      on.db.writeTxnSync(
        () => on.db.chapters.putSync(
          chapter
            ..lastPageRead = page
            ..updatedAt = DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }

    turn(tablet, 'Chapter 1', '14');
    expect(await tablet.sync(), isTrue);
    pulledPlaces.value = const [];
    expect(await phone.sync(), isTrue);
    final place = pulledPlaces.value.single;
    expect((place.lastPageRead, place.current), ('14', false));
    expect(place.device, isNotEmpty);

    pulledPlaces.value = const [];
    expect(await phone.sync(), isTrue);
    expect(pulledPlaces.value, isEmpty);
  });

  test('two used devices end up with both libraries', () async {
    final phone = await devices.add(settingsAt: 100, colour: 7);
    phone.categorise('Reading', phone.add('/a', at: 100, favorite: true));
    phone.add('/both', at: 100, favorite: true, readUpTo: 3);
    final tablet = await devices.add(settingsAt: 200, colour: 8);
    tablet.categorise('Reading', tablet.add('/b', at: 100, favorite: true));
    tablet.add('/both', at: today, favorite: true);

    for (final each in [phone, tablet, phone, tablet]) {
      expect(await each.sync(), isTrue);
    }
    for (final each in [phone, tablet]) {
      expect(each.library(), {'/a': 0, '/b': 0, '/both': 3});
      expect(each.colour, 8);
      expect(each.inCategory('Reading'), {'/a', '/b'});
      expect(each.db.categorys.countSync(), 1);
    }
    final [one, other] = [
      for (final each in [phone, tablet])
        each.db.categorys.where().findFirstSync()!.clientId,
    ];
    expect(one, other);
  });

  test("a saved word's later review reaches the other device", () async {
    final phone = await devices.add(settingsAt: 100);
    final tablet = await devices.add(settingsAt: 100);
    phone.db.writeTxnSync(
      () => phone.db.vocabularyWords.putSync(
        VocabularyWord(word: 'quay', createdAt: 1, updatedAt: 100)
          ..clientId = generateClientId()
          ..archivePath = 'Emma/Vol 1.epub',
      ),
    );
    for (final each in [phone, tablet]) {
      expect(await each.sync(), isTrue);
    }
    VocabularyWord row(SyncDevice d) =>
        d.db.vocabularyWords.where().findFirstSync()!;
    void write(SyncDevice d, void Function(VocabularyWord w) change) {
      final word = row(d);
      change(word);
      d.db.writeTxnSync(() => d.db.vocabularyWords.putSync(word));
    }

    write(
      phone,
      (w) => w
        ..stability = 3.2
        ..reviews = 1
        ..due = today
        ..scheduledAt = today - 2000
        ..updatedAt = today - 2000,
    );
    expect(await phone.sync(), isTrue);
    write(
      tablet,
      (w) => w
        ..meaning = 'wharf'
        ..updatedAt = today - 1000,
    );
    for (final each in [tablet, phone]) {
      expect(await each.sync(), isTrue);
    }
    for (final each in [phone, tablet]) {
      final word = row(each);
      expect(
        (word.meaning, word.stability, word.reviews, word.due),
        ('wharf', 3.2, 1, today),
      );
      expect(word.archivePath, 'Emma/Vol 1.epub');
    }
  });

  test("a title's choices reach the other device, and their removal", () async {
    final phone = await devices.add(settingsAt: 100);
    final tablet = await devices.add(settingsAt: 100);
    phone.add('/a', at: 100, favorite: true);
    Future<SeriesPicks> picks(SyncDevice d) async {
      await SeriesPicks.flush();
      await SeriesPicks.load(
        File('${devices.directory.path}/${d.db.name}.json'),
      );
      return SeriesPicks.of(d.title('/a').id);
    }

    Future<void> sync(SyncDevice d) async {
      final held = d.db.mangas.countSync() == 0 ? null : await picks(d);
      if (held == null) {
        await SeriesPicks.flush();
        await SeriesPicks.load(
          File('${devices.directory.path}/${d.db.name}.json'),
        );
      }
      expect(await d.sync(), isTrue);
    }

    (await picks(phone))
      ..speed = 1.5
      ..quality = '720p';
    await sync(phone);
    await sync(tablet);
    final there = await picks(tablet);
    expect((there.speed, there.quality), (1.5, '720p'));

    await Future<void>.delayed(const Duration(milliseconds: 5));
    there.speed = null;
    await sync(tablet);
    await sync(phone);
    final back = await picks(phone);
    expect((back.speed, back.quality), (null, '720p'));
    await SeriesPicks.flush();
  });

  test('each device keeps its own connection and download limits', () async {
    final phone = await devices.add(settingsAt: 100, colour: 7);
    phone.add('/a', at: 100, favorite: true);
    phone.set((s) => s.downloadOnlyOnWifi = true);
    final desktop = await devices.add(settingsAt: 200, colour: 8);
    desktop.add('/b', at: 100, favorite: true);
    desktop.set(
      (s) => s
        ..concurrentDownloads = 9
        ..autoLibraryUpdateInterval = 6,
    );

    for (final each in [phone, desktop, phone, desktop]) {
      expect(await each.sync(), isTrue);
    }
    expect(phone.colour, 8);
    expect(phone.settings.downloadOnlyOnWifi, isTrue);
    expect(phone.settings.concurrentDownloads, 2);
    expect(phone.settings.autoLibraryUpdateInterval, 0);
    expect(desktop.settings.downloadOnlyOnWifi, isFalse);
    expect(desktop.settings.concurrentDownloads, 9);
    expect(desktop.settings.autoLibraryUpdateInterval, 6);
  });

  test('an older app keeps its settings, and leaves newer ones be', () async {
    final phone = await devices.add(settingsAt: 100, colour: 7);
    phone.add('/a', at: 100, favorite: true);
    phone.set(
      (s) => s
        ..downloadOnlyOnWifi = true
        ..fullScreenReader = false
        ..downloadVideoQuality = 2,
    );
    await phone.sync();
    final taken = host.handle({'since': 0})['settings'] as Map;
    final data = Map<String, dynamic>.from(taken['data'] as Map);
    expect(data['downloadOnlyOnWifi'], isTrue);
    expect(data['fullScreenReader'], isFalse);
    expect(data.containsKey('hwdecMode'), isFalse);

    data
      ..remove('downloadVideoQuality')
      ..['downloadOnlyOnWifi'] = false
      ..['flexSchemeColorIndex'] = 8;
    host.handle({
      'settings': {'data': data, 'updatedAt': 200},
    });
    await phone.sync();
    expect(phone.colour, 8);
    expect(phone.settings.downloadVideoQuality, 2);
    expect(phone.settings.downloadOnlyOnWifi, isTrue);
  });

  test(
    'what was set up for lookups travels, the look of the page stays',
    () async {
      final phone = await devices.add(settingsAt: 100);
      phone.add('/a', at: 100, favorite: true);
      await phone.page(
        (o) => o
          ..translator = 'deepl'
          ..ankiDeck = 'Words'
          ..fontSize = 30,
      );
      await phone.sync();

      final tablet = await devices.add(settingsAt: 100);
      await tablet.page((o) => o.fontSize = 12);
      expect(tablet.settings.lookupOptions, isNull);
      expect(await tablet.sync(), isTrue);
      var there = tablet.options();
      expect(
        (there.translator, there.ankiDeck, there.fontSize),
        ('deepl', 'Words', 12),
      );

      final data = Map<String, dynamic>.from(
        (host.handle({'since': 0})['settings'] as Map)['data'] as Map,
      )..remove('lookupOptions');
      host.handle({
        'settings': {
          'data': data,
          'updatedAt': DateTime.now().millisecondsSinceEpoch + 1000,
        },
      });
      final third = await devices.add(settingsAt: 100);
      expect(await third.sync(), isTrue);
      there = third.options();
      expect((there.translator, there.ankiDeck), ('deepl', 'Words'));
    },
  );

  test(
    'a sync that keeps failing is remembered until one goes through',
    () async {
      hostDown = true;
      final phone = await devices.add(settingsAt: 100);
      expect(await phone.sync(), isFalse);
      final since = phone.stored.failingSince!;
      expect(await phone.sync(), isFalse);
      expect(phone.stored.failingSince, since);
      final first = DateTime.fromMillisecondsSinceEpoch(since);
      expect(phone.stored.stuck(first.add(const Duration(hours: 23))), isFalse);
      expect(phone.stored.stuck(first.add(const Duration(hours: 25))), isTrue);

      hostDown = false;
      phone.container.invalidate(syncHostEngineProvider);
      expect(await phone.sync(), isTrue);
      expect(phone.stored.failingSince, isNull);
    },
  );

  test('"Download only" first does not keep the rest from going up', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.categorise('Reading', phone.add('/a', at: 100, favorite: true));
    phone.add('/both', at: 100, favorite: true, readUpTo: 2);
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    tablet.categorise(
      'Reading',
      tablet.add('/b', at: 50, favorite: true, readUpTo: 1),
    );
    tablet.add('/both', at: today, favorite: true);

    expect(await tablet.sync(download: true), isTrue);
    final both = {'/a': 0, '/b': 1, '/both': 2};
    expect(tablet.library(), both);
    expect(tablet.inCategory('Reading'), {'/a', '/b'});
    await tablet.sync();
    await phone.sync();
    expect(phone.library(), both);
    expect(phone.inCategory('Reading'), {'/a', '/b'});
  });

  test('a title in two languages stays two, each its own', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/a', at: 100, favorite: true, readUpTo: 2);
    final french = phone.add('/a', at: 200, favorite: false, lang: 'fr');
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    await tablet.sync();
    expect(tablet.languages(), ['en', 'fr']);

    isar = phone.db;
    await mangaRepository.delete(french);
    await phone.sync();
    await tablet.sync();

    expect(tablet.languages(), ['en']);
    expect(tablet.library(), {'/a': 2});
  });

  test(
    'a book is one on both devices, whatever its folder is called',
    () async {
      final phone = await devices.add(settingsAt: 100);
      phone.addBook('Books/Series', at: 100, favorite: true, readUpTo: 2);
      phone.addBook('Books/Other', at: 100, favorite: true);
      final desktop = await devices.add(settingsAt: 100);
      desktop.addBook('Novels/Series', at: 200, favorite: true);
      desktop.addBook('Novels/Other', at: 200, favorite: true, readUpTo: 1);
      desktop.addBook('Comics/Other', at: 200, favorite: true, readUpTo: 2);

      for (final each in [phone, desktop, phone, desktop]) {
        expect(await each.sync(), isTrue);
      }
      expect(phone.library()['Books/Series'], 2);
      expect(phone.library()['Books/Other'], 0);
      final there = desktop.library();
      expect(there['Novels/Series'], 2);
      expect(there['Novels/Other'], 1);
      expect(there['Comics/Other'], 2);
    },
  );

  test('only a device that syncs already learns of deletions', () async {
    final phone = await devices.add(settingsAt: 100);
    final id = phone.add('/a', at: 100, favorite: true, readUpTo: 1);
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    final desktop = await devices.add(settingsAt: 100);
    await tablet.sync();
    await desktop.sync();

    isar = phone.db;
    await mangaRepository.delete(id);
    await phone.sync();

    await desktop.prefs.leaveHost();
    await desktop.prefs.useThisDeviceAsHost();
    await desktop.sync();
    expect(desktop.library(), {'/a': 1});

    await tablet.sync();
    expect(tablet.library(), isEmpty);
  });

  test('a title deleted elsewhere goes with the sync after "Download only", '
      'and is back everywhere with "Upload only"', () async {
    for (final upload in [false, true]) {
      final phone = await devices.add(settingsAt: 100);
      final tablet = await devices.add(settingsAt: 100);
      final link = '/$upload';
      final id = phone.add(link, at: 100, favorite: true, readUpTo: 1);
      await phone.sync();
      await tablet.sync();

      isar = phone.db;
      await mangaRepository.delete(id);
      await phone.sync();

      await tablet.sync(download: !upload, upload: upload);
      expect(tablet.library()[link], 1);
      for (final each in [tablet, phone]) {
        await each.sync();
        expect(each.library()[link], upload ? 1 : null);
      }
    }
  });

  test(
    'what is deleted while a sync takes the library stays deleted',
    () async {
      final store = MemorySyncStore();
      host = SyncEngine(store);
      final phone = await devices.add(settingsAt: 100);
      for (final link in ['/a', '/b', '/c', '/d']) {
        phone.add(link, at: 100, favorite: true);
      }
      await phone.sync();

      for (final (link, download, upload) in [
        ('/a', true, false),
        ('/b', false, true),
        ('/c', false, false),
      ]) {
        final tablet = await devices.add(settingsAt: 100);
        await tablet.sync();
        Future<void> undone() async {
          final title = tablet.db.mangas.filter().linkEqualTo('/d');
          final manga = title.findFirstSync()!;
          await mangaRepository.delete(manga.id!);
          tablet.db.writeTxnSync(() => tablet.db.mangas.putSync(manga));
        }

        var last = 0;
        host = _WatchedEngine(store, (number) => last = number);
        tablet.container.invalidate(syncHostEngineProvider);
        await undone();
        await tablet.sync(download: download, upload: upload);
        final requests = last;

        Future<void>? deleting;
        host = _WatchedEngine(store, (number) {
          if (number < requests) return;
          deleting ??= mangaRepository.delete(
            tablet.db.mangas.filter().linkEqualTo(link).findFirstSync()!.id!,
          );
        });
        tablet.container.invalidate(syncHostEngineProvider);
        await undone();
        expect(await tablet.sync(download: download, upload: upload), isTrue);
        await deleting;
        expect(tablet.library().keys, isNot(contains(link)), reason: link);

        await tablet.sync();
        await phone.sync();
        expect(phone.library().keys, isNot(contains(link)), reason: link);
      }
    },
  );

  test('"Upload only" keeps what is here, in a library of any size', () async {
    final phone = await devices.add(settingsAt: 100);
    final tablet = await devices.add(settingsAt: 100);
    final id = phone.add(
      '/a',
      at: 100,
      favorite: true,
      chapters: maxRowsPerEntity + 1,
    );
    Future<void> read(SyncDevice on, String chapter) {
      isar = on.db;
      return historyRepository.readNow(
        on.title('/a'),
        on.db.chapters.filter().nameEqualTo(chapter).findFirstSync()!,
      );
    }

    String? place(SyncDevice on) {
      final row = on.db.historys.where().findAllSync().single;
      return (row.chapter..loadSync()).value?.name;
    }

    await phone.sync();
    await tablet.sync();
    await read(phone, 'Chapter 2');
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await read(tablet, 'Chapter 3');
    tablet.read('/a', maxRowsPerEntity + 1, at: today);
    await tablet.sync();

    await phone.sync(upload: true);
    expect(phone.db.mangas.getSync(id)!.clientId, tablet.id('/a'));
    for (final each in [phone, tablet]) {
      await each.sync();
      expect(each.library(), {'/a': 0});
      expect(place(each), 'Chapter 2');
    }
  });

  test('a line removed from History goes on the other device too, its time '
      'stays', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/a', at: 100, favorite: true, chapters: 1);
    final tablet = await devices.add(settingsAt: 100);
    await phone.sync();
    await tablet.sync();
    Future<void> read(SyncDevice on, int seconds) {
      isar = on.db;
      final chapter = on.db.chapters.where().findFirstSync()!;
      return historyRepository.readNow(
        on.title('/a'),
        chapter,
        seconds: seconds,
      );
    }

    Future<(int, int?)> history(SyncDevice on) async {
      isar = on.db;
      final times = await historyRepository.getReadingTimesByItemType(
        ItemType.manga,
      );
      return (
        historyRepository.page([ItemType.manga], offset: 0, limit: 9).length,
        times.single,
      );
    }

    await read(phone, 40);
    await phone.sync();
    await tablet.sync();
    expect(await history(tablet), (1, 40));
    await Future<void>.delayed(const Duration(milliseconds: 2));
    isar = tablet.db;
    await historyRepository.takeOff(
      await historyRepository.getIdsByItemType(ItemType.manga),
    );
    await tablet.sync();
    await phone.sync();
    expect(await history(phone), (0, 40));

    await Future<void>.delayed(const Duration(milliseconds: 2));
    await read(phone, 5);
    await phone.sync();
    await tablet.sync();
    expect(await history(tablet), (1, 45));
  });

  test('the time spent on a title deleted on one stays on both', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/a', at: 100, favorite: true, chapters: 1);
    final tablet = await devices.add(settingsAt: 100);
    isar = phone.db;
    await historyRepository.readNow(
      phone.title('/a'),
      phone.db.chapters.where().findFirstSync()!,
      seconds: 40,
    );
    await phone.sync();
    await tablet.sync();
    await phone.remove('/a');
    await phone.sync();
    await tablet.sync();
    for (final each in [phone, tablet]) {
      isar = each.db;
      expect(each.library(), isEmpty);
      expect(await readingSeconds(ItemType.manga), 40);
    }
  });

  test('days set by hand and ids on trackers go along', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/series', at: 100, favorite: true);
    phone.change(
      '/series',
      at: 200,
      (m) => m
        ..releasePlan = const ReleasePlan({1, 4}, minute: 90).encode()
        ..trackerIds = withSourceIds(null, {'anilist': 7})
        ..seasons = '[{"name":"1","at":1}]',
    );
    final tablet = await devices.add(settingsAt: 100);
    tablet.add('/series', at: 100, favorite: true);
    Future<void> arrived() async {
      expect(await tablet.sync(), isTrue);
      final title = tablet.title('/series');
      expect(title.ownReleases!.days, {1, 4});
      expect(title.ownReleases!.minute, 90);
      expect(title.idsOnTrackers, {2: 7});
      expect(title.seasons, '[{"name":"1","at":1}]');
    }

    expect(await phone.sync(), isTrue);
    await arrived();

    final rows = host.handle({'since': 0})['manga'] as List;
    final row = {...rows.single as Map<String, dynamic>, 'updatedAt': 300}
      ..remove('releasePlan')
      ..remove('trackerIds')
      ..remove('seasons');
    host.handle({
      'since': 0,
      'manga': [row],
    });
    await arrived();
  });

  test('both seasons of a link arrive, marked as they are', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/series', at: 100, favorite: true);
    final tablet = await devices.add(settingsAt: 100);
    tablet.add('/series', at: 100, favorite: true);
    isar = phone.db;
    final mangaId = phone.db.mangas.where().findFirstSync()!.id;
    for (final season in [null, 2]) {
      await trackRepository.save(
        Track(
          mangaId: mangaId,
          syncId: 2,
          mediaId: season ?? 1,
          status: TrackStatus.watching,
          season: season,
          unlisted: season == null ? null : true,
        ),
      );
    }
    Future<void> arrived() async {
      expect(await tablet.sync(), isTrue);
      expect(
        {
          for (final t in tablet.db.tracks.where().findAllSync())
            t.season: (t.mediaId, t.unlisted),
        },
        {null: (1, null), 2: (2, true)},
      );
    }

    expect(await phone.sync(), isTrue);
    await arrived();

    final rows = host.handle({'since': 0})['tracks'] as List;
    host.handle({
      'since': 0,
      'tracks': [
        for (final row in rows.cast<Map<String, dynamic>>())
          {...row, 'updatedAt': (row['updatedAt'] as int) + 1}
            ..remove('season')
            ..remove('unlisted'),
      ],
    });
    await arrived();
  });

  test('an entry on the list wins over a link an app made by itself', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/series', at: 100, favorite: true);
    final tablet = await devices.add(settingsAt: 100);
    tablet.add('/series', at: 100, favorite: true);
    void link(SyncDevice on, {required bool listed, required int at}) {
      final row = Track(
        clientId: generateClientId(),
        mangaId: on.db.mangas.where().findFirstSync()!.id,
        syncId: 1,
        mediaId: 4,
        lastChapterRead: listed ? 8 : 0,
        status: listed ? TrackStatus.reading : TrackStatus.planToRead,
        unlisted: listed ? null : true,
        updatedAt: at,
      );
      on.db.writeTxnSync(() => on.db.tracks.putSync(row));
    }

    link(phone, listed: true, at: 200);
    link(tablet, listed: false, at: 300);
    for (final on in [phone, tablet, phone, tablet]) {
      expect(await on.sync(), isTrue);
    }

    for (final on in [phone, tablet]) {
      final row = on.db.tracks.where().findAllSync().single;
      expect(row.lastChapterRead, 8);
      expect(row.unlisted, isNull);
    }

    isar = tablet.db;
    final row = tablet.db.tracks.where().findFirstSync()!;
    await trackRepository.save(
      row
        ..unlisted = true
        ..lastChapterRead = 0,
    );
    expect(await tablet.sync(), isTrue);
    expect(await phone.sync(), isTrue);
    expect(phone.db.tracks.where().findFirstSync()!.unlisted, isTrue);
  });

  test('what waits for a tracker is kept through a sync', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/series', at: 100, favorite: true);
    final tablet = await devices.add(settingsAt: 100);
    isar = phone.db;
    await trackRepository.save(
      Track(
        mangaId: phone.db.mangas.where().findFirstSync()!.id,
        syncId: 1,
        mediaId: 4,
        lastChapterRead: 5,
        status: TrackStatus.reading,
      ),
    );
    expect(await phone.sync(), isTrue);
    expect(await tablet.sync(), isTrue);

    isar = phone.db;
    await trackRepository.change(phone.db.tracks.where().findFirstSync()!, (
      row,
    ) {
      row
        ..score = 9
        ..lastChapterRead = 6
        ..changedByHand = [TrackField.score]
        ..pendingSync = true;
      return true;
    });
    isar = tablet.db;
    // Timestamps are in milliseconds, wait so this write is later
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await trackRepository.save(
      tablet.db.tracks.where().findFirstSync()!..status = TrackStatus.onHold,
    );
    expect(await tablet.sync(), isTrue);
    expect(await phone.sync(), isTrue);

    final row = phone.db.tracks.where().findFirstSync()!;
    expect((row.score, row.lastChapterRead), (9, 6));
    expect(row.status, TrackStatus.onHold);
    expect(row.pendingSync, isTrue);
    expect(row.changedByHand, [TrackField.score]);
  });

  test('two devices that wait for one tracker send no rows in turns', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/series', at: 100, favorite: true);
    final tablet = await devices.add(settingsAt: 100);
    isar = phone.db;
    await trackRepository.save(
      Track(
        mangaId: phone.db.mangas.where().findFirstSync()!.id,
        syncId: 1,
        mediaId: 4,
        status: TrackStatus.reading,
      ),
    );
    expect(await phone.sync(), isTrue);
    expect(await tablet.sync(), isTrue);

    for (final (on, score) in [(phone, 9), (tablet, 7)]) {
      isar = on.db;
      await trackRepository.change(on.db.tracks.where().findFirstSync()!, (
        row,
      ) {
        row
          ..score = score
          ..changedByHand = [TrackField.score]
          ..pendingSync = true;
        return true;
      });
    }
    Object? stored() =>
        ((host.handle({'since': 0})['tracks'] as List).single
            as Map)['updatedAt'];
    for (final on in [phone, tablet, phone]) {
      expect(await on.sync(), isTrue);
    }
    final at = stored();
    for (final on in [tablet, phone, tablet, phone]) {
      expect(await on.sync(), isTrue);
    }

    expect(stored(), at);
    for (final (on, score) in [(phone, 9), (tablet, 7)]) {
      final row = on.db.tracks.where().findFirstSync()!;
      expect((row.score, row.pendingSync), (score, true));
    }
  });

  test('a tracker taken off is off where the title was edited later', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/series', at: 100, favorite: true);
    final tablet = await devices.add(settingsAt: 100);
    expect(await phone.sync(), isTrue);
    expect(await tablet.sync(), isTrue);

    const ids = '{"anilist":7}';
    final now = DateTime.now().millisecondsSinceEpoch;
    phone.change(
      '/series',
      at: now,
      (m) => m.trackerIds = withTrackerTakenOff(ids, 2, true, now),
    );
    tablet.change('/series', at: now + 5, (m) => m.trackerIds = ids);
    expect(await phone.sync(), isTrue);
    expect(await tablet.sync(), isTrue);

    expect(trackersTakenOff(tablet.title('/series').trackerIds), {2});
  });

  test('a link with a tracker taken off stays off', () async {
    Track link(SyncDevice on, int mediaId) => Track(
      mangaId: on.db.mangas.where().findFirstSync()!.id,
      syncId: 2,
      mediaId: mediaId,
      status: TrackStatus.reading,
    );
    Future<void> track(SyncDevice on, int mediaId) {
      isar = on.db;
      return trackRepository.saveLink(
        link(on, mediaId)..itemType = ItemType.manga,
      );
    }

    final phone = await devices.add(settingsAt: 100);
    phone.add('/series', at: 100, favorite: true);
    final tablet = await devices.add(settingsAt: 100);
    tablet.add('/series', at: 100, favorite: true);
    await track(phone, 7);
    await track(tablet, 7);
    for (final each in [phone, tablet, phone]) {
      expect(await each.sync(), isTrue);
    }
    await track(phone, 8);
    expect(await phone.sync(), isTrue);
    expect(await tablet.sync(), isTrue);
    expect(tablet.db.tracks.where().findFirstSync()!.mediaId, 8);

    isar = phone.db;
    await trackRepository.delete(phone.db.tracks.where().findFirstSync()!);
    expect(await phone.sync(), isTrue);
    expect(await tablet.sync(), isTrue);
    expect(tablet.db.tracks.countSync(), 0);
    expect(host.handle({'since': 0})['tracks'], isEmpty);
  });

  test('a word keeps its book file, whichever device changes it', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.db.writeTxnSync(
      () => phone.db.vocabularyWords.putSync(
        VocabularyWord(
          word: 'ford',
          archivePath: 'Books/Series/Vol 1.epub',
          clientId: generateClientId(),
          updatedAt: today,
        ),
      ),
    );
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    await tablet.sync();
    VocabularyWord word(SyncDevice on) =>
        on.db.vocabularyWords.where().findFirstSync()!;
    expect(word(tablet).archivePath, 'Books/Series/Vol 1.epub');

    tablet.db.writeTxnSync(
      () => tablet.db.vocabularyWords.putSync(
        word(tablet)
          ..note = 'shallow water'
          ..archivePath = null
          ..updatedAt = today + 1000,
      ),
    );
    await tablet.sync();
    await phone.sync();
    expect(word(phone).note, 'shallow water');
    expect(word(phone).archivePath, 'Books/Series/Vol 1.epub');
  });

  test('a newer text file on one device leaves the places of the older one '
      'on the other in their sections', () async {
    Iterable<Chapter> rows(SyncDevice on) =>
        on.db.chapters.where().findAllSync();
    Chapter row(SyncDevice on, String name) =>
        rows(on).singleWhere((c) => c.name == name);
    final phone = await devices.add(settingsAt: 100);
    final manga =
        Manga(
            source: 'local',
            author: '',
            artist: '',
            genre: const [],
            imageUrl: '',
            lang: '',
            link: 'Books/Novel',
            name: 'Novel',
            status: Status.unknown,
            description: '',
            sourceId: null,
            isLocalArchive: true,
            itemType: ItemType.novel,
            favorite: true,
          )
          ..clientId = 7
          ..updatedAt = 100;
    Chapter chapter(int id, String name, String url) =>
        Chapter(
            mangaId: manga.id,
            name: name,
            url: url,
            archivePath: 'Books/Novel.txt',
            updatedAt: 100,
          )
          ..clientId = id
          ..manga.value = manga;
    phone.db.writeTxnSync(() {
      phone.db.mangas.putSync(manga);
      for (final c in [
        chapter(11, 'Chapter 1', 's0'),
        chapter(12, 'Chapter 2', 's1'),
      ]) {
        phone.db.chapters.putSync(c);
        c.manga.saveSync();
      }
    });
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    await tablet.sync();
    tablet.db.writeTxnSync(
      () => tablet.db.chapters.putAllSync([
        for (final c in rows(tablet)) c..fileStamp = 'old',
      ]),
    );

    String place(int s) =>
        '{"cfi":"epubcfi(/6/${2 * s + 2}!/4/2)","section":"s$s"}';
    final second = row(phone, 'Chapter 2');
    final first = row(phone, 'Chapter 1');
    phone.db.writeTxnSync(() {
      final intro = chapter(13, 'Novel', 's0')
        ..isRead = true
        ..updatedAt = today;
      phone.db.chapters.putSync(intro);
      intro.manga.saveSync();
      phone.db.chapters.putSync(
        first
          ..url = 's1'
          ..updatedAt = today,
      );
      phone.db.chapters.putSync(
        second
          ..url = 's2'
          ..isRead = true
          ..position = place(2)
          ..updatedAt = today,
      );
    });
    await phone.sync();
    await tablet.sync();

    expect(
      {for (final c in rows(tablet)) c.name: c.url},
      {'Chapter 1': 's0', 'Chapter 2': 's1'},
    );
    final there = row(tablet, 'Chapter 2');
    expect((there.isRead, there.position), (true, place(1)));

    tablet.db.writeTxnSync(() {
      final manga = tablet.db.mangas.where().findFirstSync()!;
      for (final (c, url) in [
        (chapter(23, 'Novel', 's0')..mangaId = manga.id, 's0'),
        (row(tablet, 'Chapter 1'), 's1'),
        (there, 's2'),
      ]) {
        tablet.db.chapters.putSync(
          c
            ..url = url
            ..fileStamp = 'new'
            ..updatedAt = today + 1,
        );
        c.manga
          ..value = manga
          ..saveSync();
      }
    });
    await tablet.sync();
    await phone.sync();
    for (final each in [phone, tablet]) {
      expect(
        {for (final c in rows(each)) c.name: (c.url, c.isRead ?? false)},
        {
          'Novel': ('s0', true),
          'Chapter 1': ('s1', false),
          'Chapter 2': ('s2', true),
        },
      );
    }
  });

  test('what is deleted and made again before a sync stays', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.categorise(
      'Reading',
      phone.add('/a', at: 100, favorite: true, readUpTo: 2),
    );
    phone.add('/b', at: 100, favorite: true, readUpTo: 1);
    phone.save('quay', at: 100);
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    await tablet.sync();
    tablet.read('/a', 3, at: today);
    await tablet.sync();

    await phone.clear();
    phone.categorise(
      'Reading',
      phone.add('/a', at: today + 1000, favorite: true, readUpTo: 1),
      at: today + 1000,
    );
    phone.save('quay', at: today + 1000);
    for (final each in [phone, tablet, phone]) {
      expect(await each.sync(), isTrue);
    }
    for (final each in [phone, tablet]) {
      expect(each.library(), {'/a': 3});
      expect(each.db.chapters.countSync(), 3);
      expect(each.inCategory('Reading'), {'/a'});
      expect(each.db.categorys.countSync(), 1);
      expect(each.db.vocabularyWords.countSync(), 1);
      expect(each.db.changedParts.countSync(), 0);
    }
    expect(phone.id('/a'), tablet.id('/a'));
  });

  test('a title added to the library elsewhere outlives a clean-up', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/a', at: 100, favorite: false);
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    await tablet.sync();
    tablet.change('/a', (m) => m.favorite = true, at: today);

    isar = phone.db;
    await mangaRepository.forgetHere(phone.db.mangas.where().findAllSync());
    for (final each in [phone, tablet, phone]) {
      expect(await each.sync(), isTrue);
    }
    expect(tablet.library(), {'/a': 0});
    expect(phone.library(), {'/a': 0});
  });

  test('a deleted title restored from a backup is back everywhere', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/a', at: 100, favorite: true, readUpTo: 2);
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    await tablet.sync();
    final backup = (
      phone.db.mangas.where().findAllSync(),
      phone.db.chapters.where().findAllSync(),
    );
    await phone.clear();
    for (final each in [phone, tablet]) {
      expect(await each.sync(), isTrue);
      expect(each.library(), isEmpty);
    }

    phone.db.writeTxnSync(() {
      phone.db.mangas.putAllSync(backup.$1);
      phone.db.chapters.putAllSync(backup.$2);
    });
    await phone.prefs.sendAllNext();
    for (final each in [phone, tablet]) {
      expect(await each.sync(), isTrue);
      expect(each.library(), {'/a': 2});
    }
  });

  test('a restore that could not be sent takes the others back later, but '
      'not what was read since', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/a', at: 100, favorite: true);
    phone.add('/b', at: 100, favorite: true);
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    await tablet.sync();
    final backup = phone.db.chapters.where().findAllSync();
    phone.read('/a', 2, at: today - 3000);
    for (final each in [phone, tablet]) {
      expect(await each.sync(), isTrue);
      expect(each.library(), {'/a': 2, '/b': 0});
    }

    phone.db.writeTxnSync(() => phone.db.chapters.putAllSync(backup));
    await phone.prefs.sendAllNext(restoredAt: today - 2000);
    for (final down in [true, false]) {
      hostDown = down;
      phone.container.invalidate(syncHostEngineProvider);
      if (down) expect(await phone.sync(), isFalse);
    }
    expect(phone.stored.restoredAt, isNotNull);
    phone.read('/b', 1, at: today - 1000);
    tablet.read('/a', 1, at: today - 1000);
    for (final each in [phone, tablet, phone]) {
      expect(await each.sync(), isTrue);
    }
    for (final each in [phone, tablet]) {
      expect(each.library(), {'/a': 1, '/b': 1});
    }
    expect(phone.stored.restoredAt, isNull);
  });

  test('"Download" leaves the upload a restore still owes', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/a', at: 100, favorite: true, readUpTo: 2);
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    await tablet.sync();

    phone.read('/a', 3, at: today - 3000);
    await phone.prefs.sendAllNext(restoredAt: today - 2000);
    expect(await phone.sync(download: true), isTrue);
    expect(phone.stored.restoredAt, isNotNull);

    for (final each in [phone, tablet]) {
      expect(await each.sync(), isTrue);
    }
    expect(tablet.library(), {'/a': 3});
    expect(phone.stored.restoredAt, isNull);
  });

  test("a change made here after a sync with a device whose clock is ahead "
      'still reaches it', () async {
    final pc = await devices.add(settingsAt: 100);
    final ahead = today + const Duration(minutes: 10).inMilliseconds;
    pc.add('/a', at: 100, favorite: true);
    await pc.sync();
    final phone = await devices.add(settingsAt: 100);
    await phone.sync();
    pc.read('/a', 1, at: ahead);
    await pc.sync();
    await phone.sync();
    expect(phone.library(), {'/a': 1});

    Future<void> mark(bool read) async {
      final chapter = phone.db.chapters
          .filter()
          .nameEqualTo('Chapter 1')
          .findFirstSync()!;
      phone.db.writeTxnSync(
        () => phone.db.chapters.putSync(
          chapter
            ..isRead = read
            ..lastPageRead = '1'
            ..updatedAt = DateTime.now().millisecondsSinceEpoch,
        ),
      );
      expect(await phone.sync(), isTrue);
      expect(await pc.sync(), isTrue);
    }

    for (final read in [false, true, false]) {
      await mark(read);
      for (final each in [phone, pc]) {
        expect(each.library(), {'/a': read ? 1 : 0});
      }
    }
  });

  test('reading on takes nothing back of what was changed elsewhere', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.add('/a', at: 100, favorite: true);
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    await tablet.sync();
    tablet.categorise('Reading', tablet.title('/a').id!, at: today);
    tablet.change('/a', (m) => m.name = 'Named there', at: today);
    await tablet.sync();

    isar = phone.db;
    await historyRepository.readNow(
      phone.title('/a'),
      phone.db.chapters.where().findFirstSync()!,
    );
    final readAt = phone.title('/a').lastRead!;
    expect(readAt, greaterThan(0));
    for (final each in [phone, tablet, phone]) {
      expect(await each.sync(), isTrue);
    }
    for (final each in [phone, tablet]) {
      expect(each.title('/a').name, 'Named there');
      expect(each.inCategory('Reading'), {'/a'});
      expect(each.title('/a').lastRead, readAt);
    }
  });

  test('titles two devices put in categories apart are in both', () async {
    final phone = await devices.add(settingsAt: 100);
    phone.categorise('Reading', phone.add('/a', at: 100, favorite: true));
    final tablet = await devices.add(settingsAt: 100);
    tablet.categorise('Later', tablet.add('/a', at: 200, favorite: true));
    for (final each in [phone, tablet, phone]) {
      expect(await each.sync(), isTrue);
    }
    for (final each in [phone, tablet]) {
      expect(each.inCategory('Reading'), {'/a'});
      expect(each.inCategory('Later'), {'/a'});
    }
  });

  test('titles made one take their chapters along on every device', () async {
    final phone = await devices.add(settingsAt: 100);
    final kept = phone.add('/a', at: 100, favorite: true, readUpTo: 1);
    final other = phone.add('/b', at: 100, favorite: true, readUpTo: 2);
    await phone.sync();
    final tablet = await devices.add(settingsAt: 100);
    await tablet.sync();
    final title = phone.db.mangas.getSync(other)!;
    Future<void> read(int seconds) {
      isar = tablet.db;
      return readingDayRepository.add(title, seconds: seconds);
    }

    await read(30);
    for (final each in [tablet, phone]) {
      expect(await each.sync(), isTrue);
    }

    await read(15);
    isar = phone.db;
    await mergeTitles(kept, [other]);
    for (final each in [phone, tablet]) {
      expect(await each.sync(), isTrue);
      expect(each.library(), {'/a': 3});
      expect(each.db.chapters.countSync(), 6);
    }
    for (final each in [tablet, phone]) {
      expect(await each.sync(), isTrue);
    }
    for (final each in [phone, tablet]) {
      final day = each.db.readingDays.where().findAllSync().single;
      expect((day.link, day.seconds, day.own), ('/a', 45, each == tablet));
    }
  });

  test('the days read on two devices add up, and nothing twice', () async {
    final phone = await devices.add(settingsAt: 100);
    final tablet = await devices.add(settingsAt: 100);
    final title = phone.db.mangas.getSync(
      phone.add('/series', at: 100, favorite: true),
    )!;

    Future<void> read(SyncDevice device, int seconds) {
      isar = device.db;
      return readingDayRepository.add(title, seconds: seconds);
    }

    List<(int, bool)> days(SyncDevice device) => [
      for (final row in device.db.readingDays.where().findAllSync())
        (row.seconds, row.own),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    await read(phone, 60);
    await read(tablet, 30);
    for (final each in [phone, tablet, phone]) {
      expect(await each.sync(), isTrue);
    }
    expect(days(phone), [(30, false), (60, true)]);
    expect(days(tablet), [(30, true), (60, false)]);

    await read(tablet, 45);
    for (final each in [tablet, phone, tablet]) {
      expect(await each.sync(), isTrue);
    }
    expect(days(phone), [(60, true), (75, false)]);
    expect(days(tablet), [(60, false), (75, true)]);

    phone.change(
      '/series',
      (m) => m
        ..source = 'New'
        ..link = '/new'
        ..name = 'Its new name',
      at: today,
    );
    isar = phone.db;
    final moved = phone.db.mangas.where().findFirstSync()!;
    phone.db.writeTxnSync(
      () => readingDayRepository.followTitleSync((
        name: title.name,
        source: title.source,
        lang: title.lang,
        link: title.link,
      ), moved),
    );
    for (final each in [phone, tablet, tablet, phone]) {
      expect(await each.sync(), isTrue);
    }
    for (final each in [phone, tablet]) {
      expect(
        {
          for (final d in each.db.readingDays.where().findAllSync())
            (d.name, d.source, d.link),
        },
        {('Its new name', 'New', '/new')},
      );
    }
    expect(days(phone), [(60, true), (75, false)]);
    expect(days(tablet), [(60, false), (75, true)]);
  });

  test('paired again with the same host, a device sends all it has', () async {
    final phone = await devices.add(settingsAt: 100);
    await phone.prefs.useHost('https://10.0.0.2:53319', 'F');
    await phone.prefs.setSynced(since: 900, lastSync: 900, uploadedFrom: 800);

    await phone.prefs.useHost('https://10.0.0.3:53319', 'F');
    var prefs = phone.db.syncPreferences.getSync(1)!;
    expect((prefs.since, prefs.lastSync), (900, 900));
    expect(prefs.uploadedFrom, 0);

    await phone.prefs.useHost('https://10.0.0.3:53319', 'OTHER');
    prefs = phone.db.syncPreferences.getSync(1)!;
    expect((prefs.since, prefs.lastSync), (0, null));
  });
}
