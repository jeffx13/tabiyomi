import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:mangayomi/services/sync/storage/storage_providers.dart';
import 'package:mangayomi/services/sync_host/isar_sync_store.dart';
import 'package:mangayomi/services/sync_server.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';

import 'memory_storage.dart';
import '../../../support/sync_device.dart';

void main() {
  late MemoryStorage storage;
  final devices = SyncDevices((
    preference: () => SyncPreference(
      syncId: 1,
      server: 'https://cloud.example.org',
      storage: SyncPreference.webDav,
      syncOn: true,
    ),
    overrides: (db, number) => [
      syncStorageProvider.overrideWith((ref) async => storage),
      syncStorageDeviceProvider.overrideWith(
        (ref) async => (id: '$number' * 16, name: 'device $number'),
      ),
      syncStorageStoreProvider.overrideWith(
        (ref) async =>
            (store: IsarSyncStore(db) as SyncStore, clear: () async {}),
      ),
    ],
  ));

  setUp(() => storage = MemoryStorage());

  final today = DateTime.now().millisecondsSinceEpoch;

  Future<void> settle(List<SyncDevice> all) async {
    for (var round = 0; round < 2; round++) {
      for (final each in all) {
        expect(await each.sync(), isTrue);
      }
    }
    final files = storage.names;
    for (final each in all) {
      storage.asked.clear();
      expect(await each.sync(), isTrue);
      expect(storage.asked, ['list sync']);
    }
    expect(storage.names, files);
  }

  test('a new device takes the library, the places and the settings, and '
      'they go on from each other', () async {
    final phone = await devices.add(colour: 7);
    phone.add('/series', at: 100, readUpTo: 1);
    expect(await phone.sync(), isTrue);

    final tablet = await devices.add(settingsAt: today);
    expect(await tablet.sync(), isTrue);
    expect(tablet.library(), {'/series': 1});
    expect(tablet.colour, 7);

    tablet.read('/series', 2, at: today);
    await settle([tablet, phone]);
    expect(phone.library(), {'/series': 2});
  });

  test('a title two devices added apart settles, and its removal reaches the '
      'other under its own id', () async {
    final phone = await devices.add();
    phone.add('/both', at: 100, readUpTo: 2);
    phone.add('/a', at: 100);
    final tablet = await devices.add();
    tablet.add('/both', at: 200);
    tablet.add('/b', at: 100);

    await settle([phone, tablet]);
    for (final each in [phone, tablet]) {
      expect(each.library(), {'/a': 0, '/b': 0, '/both': 2});
      expect(each.db.mangas.countSync(), 3);
      expect(each.db.chapters.countSync(), 9);
    }

    await phone.remove('/both');
    await settle([phone, tablet]);
    for (final each in [phone, tablet]) {
      expect(each.library().keys, unorderedEquals(['/a', '/b']));
    }
  });

  test("a day's reading and a title's choices go along", () async {
    final phone = await devices.add();
    phone.add('/series', at: 100);
    isar = phone.db;
    await readingDayRepository.add(phone.title('/series'), seconds: 60);
    final kept = [
      for (final name in ['phone', 'tablet'])
        File('${devices.directory.path}/$name.json'),
    ];
    await SeriesPicks.load(kept[0]);
    SeriesPicks.of(phone.title('/series').id).speed = 1.5;
    expect(await phone.sync(), isTrue);
    await SeriesPicks.flush();

    final tablet = await devices.add();
    await SeriesPicks.load(kept[1]);
    expect(await tablet.sync(), isTrue);
    expect(SeriesPicks.of(tablet.title('/series').id).speed, 1.5);
    final day = tablet.db.readingDays.where().findAllSync().single;
    expect((day.seconds, day.own), (60, false));
    await SeriesPicks.flush();
  });

  test('a change to the storage waits for the sync that runs', () async {
    final phone = await devices.add();
    phone.add('/a', at: 100);
    final syncing = phone.sync();
    final server = phone.container.read(syncServerProvider(syncId: 1).notifier);
    var sent = <String>[];
    await server.alone(() async => sent = storage.names);
    expect(sent, hasLength(1));
    expect(await syncing, isTrue);
  });

  test('three devices at once, one long away, one new', () async {
    final phone = await devices.add();
    final tablet = await devices.add();
    final pc = await devices.add();
    phone.add('/a', at: 100);
    tablet.add('/b', at: 100);
    pc.add('/c', at: 100);
    for (final each in [phone, tablet]) {
      expect(await each.sync(), isTrue);
    }
    for (var i = 1; i <= 3; i++) {
      phone.read('/a', i, at: today + i);
      expect(await phone.sync(), isTrue);
    }
    await settle([pc, tablet, phone]);
    final late = await devices.add(settingsAt: today);
    late.add('/a', at: today);
    await settle([late, pc, tablet, phone]);
    for (final each in [phone, tablet, pc, late]) {
      expect(each.library(), {'/a': 3, '/b': 0, '/c': 0});
    }
  });
}
