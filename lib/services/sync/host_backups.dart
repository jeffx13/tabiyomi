import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/automatic_backups.dart';
import 'package:mangayomi/services/sync/sync_transport.dart';
import 'package:mangayomi/services/sync_host/sync_secrets.dart';
import 'package:mangayomi/src/rust/api/sync_host.dart';
import 'package:mangayomi/utils/connectivity.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';
import 'package:path/path.dart' as p;

typedef SyncPost = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> body,
);

Future<Map<String, dynamic>?> askHost(
  SyncPost post,
  Map<String, Object?> request,
) async =>
    (await post(backupRequest(request)))['backup'] as Map<String, dynamic>?;

typedef BackupOffer = ({int? size, int? limit});

Future<BackupOffer> sendBackup(
  SyncPost post,
  File file, {
  required int madeAt,
}) async {
  final size = await file.length();
  final request = <String, Object?>{
    'op': 'put',
    'name': p.basename(file.path),
    'size': size,
    'sha256': (await sha256.bind(file.openRead()).first).toString(),
    'madeAt': madeAt,
  };
  var requests = 2 * (size ~/ BackupShelf.partBytes) + 8;
  final reader = await file.open();
  try {
    var answer = await askHost(post, request);
    while (true) {
      if (answer == null) return (size: null, limit: null);
      if (answer['tooLarge'] case final int limit) {
        return (size: null, limit: limit);
      }
      if (answer['done'] == true) return (size: size, limit: null);
      if (--requests < 0) throw StateError('The host does not take the backup');
      final have = answer['have'] as int;
      await reader.setPosition(have);
      final part = await reader.read(min(BackupShelf.partBytes, size - have));
      answer = await askHost(post, {
        ...request,
        'offset': have,
        'data': base64Encode(part),
      });
    }
  } finally {
    await reader.close();
  }
}

Future<PeerSyncTransport> hostTransport(
  SyncPreference prefs, {
  required int timeoutSeconds,
  void Function(String address)? onReached,
}) async {
  final identity = await SyncSecrets().identity();
  return PeerSyncTransport.trying(
    prefs.peerAddresses,
    (address) => SyncPeerClient(
      identity: identity,
      baseUrl: address,
      hostFingerprint: prefs.hostFingerprint!,
      timeoutSeconds: timeoutSeconds,
    ),
    onReached: onReached,
  );
}

final hostPostProvider = FutureProvider.autoDispose<SyncPost?>((ref) async {
  ref.watch(synchingProvider(syncId: 1).select((p) => p.hostFingerprint));
  final prefs = ref.read(synchingProvider(syncId: 1));
  if (prefs.hostFingerprint == null) return null;
  return (await hostTransport(prefs, timeoutSeconds: 15)).postSync;
});

typedef HostBackup = ({KeptBackup backup, bool yours});

final hostBackupsProvider = FutureProvider.autoDispose<List<HostBackup>?>((
  ref,
) async {
  ref.watch(synchingProvider(syncId: 1).select((p) => p.backupCopiedAt));
  final post = await ref.watch(hostPostProvider.future);
  return post == null ? null : listHostBackups(post);
}, retry: (_, _) => null);

Future<List<HostBackup>?> listHostBackups(SyncPost post) async {
  final answer = await askHost(post, {'op': 'list'});
  if (answer == null) return null;
  return [
    for (final file in (answer['files'] as List).cast<Map<String, dynamic>>())
      (backup: KeptBackup.fromJson(file), yours: file['yours'] == true),
  ];
}

class BackupGone implements Exception {}

Future<File?> downloadHostBackup(
  SyncPost post,
  KeptBackup backup,
  Directory into, {
  void Function(int received)? onProgress,
  bool Function()? cancelled,
}) async {
  await into.create(recursive: true);
  final part = File(p.join(into.path, '${p.basename(backup.sha256)}.part'));
  var have = await part.exists() ? await part.length() : 0;
  if (have > backup.size) {
    await part.delete();
    have = 0;
  }
  final writer = await part.open(mode: FileMode.append);
  try {
    while (have < backup.size) {
      if (cancelled?.call() ?? false) return null;
      final answer = await askHost(post, {
        'op': 'get',
        'device': backup.device,
        'name': backup.name,
        'offset': have,
      });
      if (answer?['data'] case final String data when data.isNotEmpty) {
        final bytes = base64Decode(data);
        await writer.writeFrom(bytes);
        have += bytes.length;
        onProgress?.call(have);
      } else {
        throw BackupGone();
      }
    }
  } finally {
    await writer.close();
  }
  final digest = await sha256.bind(part.openRead()).first;
  if (digest.toString() != backup.sha256) {
    await part.delete();
    throw const FormatException('The download is damaged');
  }
  return part.rename(p.join(into.path, p.basename(backup.name)));
}

Future<void> copyBackupToHost(Ref ref, SyncPost post, {int syncId = 1}) async {
  try {
    final prefs = ref.read(synchingProvider(syncId: syncId));
    final host = prefs.hostFingerprint;
    if (host == null || prefs.copyBackups == false) return;
    final directory = await automaticBackupDirectory(
      settingsRepository.current.autoBackupLocation ?? '',
    );
    if (!await directory.exists()) return;
    final name = newestAutoBackup([
      await for (final entry in directory.list())
        if (entry is File) p.basename(entry.path),
    ]);
    if (name == null || name == prefs.copiedBackup) return;
    if ((settingsRepository.current.downloadOnlyOnWifi ?? false) &&
        !isUnmetered(await Connectivity().checkConnectivity())) {
      return;
    }
    final file = File(p.join(directory.path, name));
    if (await file.length() == 0) return;
    final offer = await sendBackup(
      post,
      file,
      madeAt: (await file.lastModified()).millisecondsSinceEpoch,
    );
    if (!ref.mounted ||
        ref.read(synchingProvider(syncId: syncId)).hostFingerprint != host) {
      return;
    }
    await ref
        .read(synchingProvider(syncId: syncId).notifier)
        .offeredBackup(name, size: offer.size, limit: offer.limit);
  } catch (error, stack) {
    recordError(error, stack: stack, source: 'sync_backup');
  }
}
