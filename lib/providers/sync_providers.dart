import 'dart:convert';

import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/repositories/sync_preference_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
part 'sync_providers.g.dart';

@riverpod
class Synching extends _$Synching {
  @override
  SyncPreference build({required int? syncId}) {
    ref.keepAlive();
    return syncPreferenceRepository.getById(syncId!) ??
        SyncPreference(syncId: 1);
  }

  Future<void> useHost(
    String server,
    String fingerprint, {
    List<String> addresses = const [],
    String? name,
  }) async {
    if (state.hostFingerprint != fingerprint) _startOver();
    state
      ..rowsSince = null
      ..uploadedFrom = 0
      ..wordsSince = null
      ..picksSince = null
      ..daysSince = null
      ..copiedBackup = null;
    await syncPreferenceRepository.save(
      state
        ..server = server
        ..storage = null
        ..hostName = name
        ..hostFingerprint = fingerprint
        ..hostAddresses = addresses.isEmpty ? null : addresses,
    );
    ref.invalidateSelf();
  }

  Future<void> useStorage(String storage, String address) async {
    _startOver();
    await syncPreferenceRepository.save(
      state
        ..server = address
        ..storage = storage
        ..hostName = null
        ..hostFingerprint = null
        ..hostAddresses = null
        ..syncOn = true,
    );
    ref.invalidateSelf();
  }

  Future<void> sendAllNext({int? restoredAt}) async {
    await syncPreferenceRepository.save(
      state
        ..restoredAt = restoredAt
        ..uploadedFrom = 0
        ..wordsSince = null
        ..picksSince = null
        ..daysSince = null,
    );
    ref.invalidateSelf();
  }

  Future<void> useThisDeviceAsHost() async {
    _startOver();
    await syncPreferenceRepository.save(
      state
        ..server = SyncPreference.thisDeviceHost
        ..storage = null
        ..hostName = null
        ..hostFingerprint = null
        ..hostAddresses = null,
    );
    ref.invalidateSelf();
  }

  Future<void> setHostEnabled(bool value) async {
    await syncPreferenceRepository.save(state..hostEnabled = value);
    ref.invalidateSelf();
  }

  Future<void> leaveHost() async {
    _startOver();
    await syncPreferenceRepository.save(
      state
        ..server = null
        ..storage = null
        ..hostName = null
        ..hostFingerprint = null
        ..hostAddresses = null,
    );
    ref.invalidateSelf();
  }

  Future<void> rememberHostAddress(String address) async {
    if (state.server == address || state.hostFingerprint == null) return;
    await syncPreferenceRepository.save(state..server = address);
    ref.invalidateSelf();
  }

  Future<void> rememberHostName(String name) async {
    if (state.hostName == name || state.hostFingerprint == null) return;
    await syncPreferenceRepository.save(state..hostName = name);
    ref.invalidateSelf();
  }

  void _startOver() {
    state
      ..since = 0
      ..rowsSince = null
      ..restoredAt = null
      ..aheadRows = null
      ..uploadedFrom = null
      ..wordsSince = null
      ..picksSince = null
      ..daysSince = null
      ..lastSync = null
      ..failingSince = null
      ..failure = null
      ..copiedBackup = null
      ..backupCopiedAt = null
      ..backupCopiedSize = null
      ..backupLimit = null
      ..hostKeepsNoBackups = null;
  }

  /// One write, saving a stale row again resets since
  Future<void> setSynced({
    required int since,
    required int lastSync,
    int? uploadedFrom,
    int? wordsSince,
    int? picksSince,
    int? daysSince,
    int? rowsSince,
    bool sentAll = false,
    Map<String, List<int>> ahead = const {},
  }) async {
    final sentFrom = uploadedFrom ?? state.uploadedFrom ?? state.since ?? 0;
    final held = {
      if (state.aheadRows case final rows?)
        for (final MapEntry(:key, :value)
            in (jsonDecode(rows) as Map<String, dynamic>).entries)
          if (uploadedFrom == null || (value as List).first > uploadedFrom)
            key: value,
      ...ahead,
    };
    await syncPreferenceRepository.save(
      state
        ..aheadRows = held.isEmpty ? null : jsonEncode(held)
        ..since = since
        ..rowsSince = rowsSince
        ..restoredAt = sentAll ? null : state.restoredAt
        ..uploadedFrom = sentFrom
        ..wordsSince = wordsSince ?? state.wordsSince
        ..picksSince = picksSince ?? state.picksSince
        ..daysSince = daysSince ?? state.daysSince
        ..lastSync = lastSync
        ..failingSince = null
        ..failure = null,
    );
    ref.invalidateSelf();
  }

  Future<void> setFailing(String failure) async {
    await syncPreferenceRepository.update(
      syncId!,
      (row) => row
        ..failingSince ??= DateTime.now().millisecondsSinceEpoch
        ..failure = failure,
    );
    if (ref.mounted) ref.invalidateSelf();
  }

  Future<void> setSyncOn(bool value) => _choose(state..syncOn = value);

  Future<void> setBooksToo(bool value) => _choose(state..booksToo = value);

  Future<void> setBooksWifiOnly(bool value) =>
      _choose(state..booksWifiOnly = value);

  /// Reload after the write, a running sync writes its old row back
  Future<void> _choose(SyncPreference chosen) async {
    await syncPreferenceRepository.save(chosen);
    ref.invalidateSelf();
  }

  Future<void> offeredBackup(String name, {int? size, int? limit}) async {
    await syncPreferenceRepository.update(syncId!, (row) {
      row
        ..copiedBackup = name
        ..backupLimit = limit
        ..hostKeepsNoBackups = size == null && limit == null;
      if (size != null) {
        row
          ..backupCopiedAt = DateTime.now().millisecondsSinceEpoch
          ..backupCopiedSize = size;
      }
    });
    ref.invalidateSelf();
  }

  Future<void> setCopyBackups(bool value) =>
      _choose(state..copyBackups = value);

  Future<void> setAutoSyncFrequency(int value) =>
      _choose(state..autoSyncFrequency = value);
}

@riverpod
class RestoreSyncGuard extends _$RestoreSyncGuard {
  @override
  bool build() {
    ref.keepAlive();
    return false;
  }

  int _held = 0;

  void start() {
    _held++;
    state = true;
  }

  void finish() {
    if (--_held == 0) state = false;
  }
}
