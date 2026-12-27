import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/db.dart' as app;
import 'package:mangayomi/services/source_workers.dart';

import 'test_paths.dart';

/// The test binding blocks all requests, even the Isar library download
Future<void> loadIsar() async {
  final blocked = HttpOverrides.current;
  HttpOverrides.global = null;
  try {
    await Isar.initializeIsarCore(download: true);
  } finally {
    HttpOverrides.global = blocked;
  }
}

/// Stop listeners in addTearDown, not tearDown, or Isar writes to freed memory
Future<Isar> openTestDb() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  // A worker would keep the database open for the next test.
  sourceWorkers.size = 0;
  await loadIsar();
  final db = app.isar = await StorageProvider().initDB(testFolder().path);
  addTearDown(() async {
    if (!db.isOpen) return;
    // With few threads, close() can hang on a read from a finished test
    await db
        .close(deleteFromDisk: true)
        .timeout(const Duration(seconds: 5), onTimeout: () => false);
  });
  return db;
}
