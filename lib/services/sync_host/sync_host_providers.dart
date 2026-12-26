import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/sync_host/host_row.dart';
import 'package:mangayomi/services/sync_host/isar_sync_store.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';
import 'package:path/path.dart' as p;

final syncHostEngineProvider = FutureProvider<SyncEngine>((ref) async {
  ref.keepAlive();
  final dir = await StorageProvider().getDatabaseDirectory();
  final db = await Isar.open(
    [HostRowSchema],
    directory: dir!.path,
    name: 'mangayomiSyncHost',
    inspector: false,
  );
  ref.onDispose(db.close);
  return SyncEngine(IsarSyncStore(db));
});

final syncBackupShelfProvider = FutureProvider<BackupShelf>((ref) async {
  ref.keepAlive();
  final dir = await StorageProvider().getDatabaseDirectory();
  return BackupShelf(Directory(p.join(dir!.path, 'sync_backups')));
});

final keptBackupsProvider = FutureProvider.autoDispose<List<KeptBackup>>(
  (ref) async => (await ref.watch(syncBackupShelfProvider.future)).list(),
);
