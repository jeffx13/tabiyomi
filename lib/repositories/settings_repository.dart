import 'dart:async';
import 'dart:convert';

import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/device_local_settings.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';
import 'package:mangayomi/utils/error_toast.dart';

class SettingsRepository {
  Settings get current => isar.settings.getSync(227)!;

  Settings? get currentOrNull {
    try {
      return isar.settings.getSync(227);
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'settings_repository');
      return null;
    }
  }

  Future<Settings?> get currentAsync => isar.settings.get(227);

  List<Settings> getAll() => isar.settings.filter().idIsNotNull().findAllSync();

  Stream<Settings> watch() =>
      isar.settings.where().idEqualTo(227).live().map((l) => l.first);

  Future<void> update(void Function(Settings s) mutate, {bool found = false}) =>
      dbWriteQueue.run(() {
        isar.writeTxnSync(() {
          final s = currentOrNull ?? Settings();
          final shared = jsonEncode(sharedSettings(s));
          mutate(s);
          if (!found && jsonEncode(sharedSettings(s)) != shared) {
            s.updatedAt = DateTime.now().millisecondsSinceEpoch;
          }
          isar.settings.putSync(s);
        });
      });

  void forgetSync(bool Function(Settings s) forget) {
    final s = currentOrNull;
    if (s != null && forget(s)) isar.settings.putSync(s);
  }

  void putSync(Settings s) => isar.settings.putSync(s);

  void putAllSync(List<Settings> settingsList) =>
      isar.settings.putAllSync(settingsList);

  void clearSync() => isar.settings.clearSync();

  Future<T> transaction<T>(FutureOr<T> Function() body) =>
      dbWriteQueue.run(body);
}

final settingsRepository = SettingsRepository();
