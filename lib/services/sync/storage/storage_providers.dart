import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' show Client;
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/services/sync/storage/drive_sign_in.dart';
import 'package:mangayomi/services/sync/storage/drive_storage.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/sync/storage/storage_sign_in.dart';
import 'package:mangayomi/services/sync/storage/storage_sync.dart';
import 'package:mangayomi/services/sync/storage/sync_storage.dart';
import 'package:mangayomi/services/sync/storage/webdav_storage.dart';
import 'package:mangayomi/services/sync_host/host_row.dart';
import 'package:mangayomi/services/sync_host/isar_sync_store.dart';
import 'package:mangayomi/services/sync_host/peer_pairing.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';

final syncStorageStoreProvider =
    FutureProvider<({SyncStore store, Future<void> Function() clear})>((
      ref,
    ) async {
      ref.keepAlive();
      final dir = await StorageProvider().getDatabaseDirectory();
      final db = await Isar.open(
        [HostRowSchema],
        directory: dir!.path,
        name: 'tabiyomiSyncStorage',
        inspector: false,
      );
      ref.onDispose(db.close);
      return (
        store: IsarSyncStore(db) as SyncStore,
        clear: () => db.writeTxn(() => db.hostRows.clear()),
      );
    }, retry: _once);

WebDavStorage webDavStorage(WebDavSignIn signIn) => WebDavStorage(
  address: WebDavStorage.parseAddress(signIn.address)!,
  user: signIn.user,
  password: signIn.password,
  basic: signIn.basic,
  client: storageHttpClient(),
);

/// The native HTTP client can't send WebDAV's methods
Client storageHttpClient() => MClient.httpClient(
  reqcopyWith: {
    'useDartHttpClient': true,
    'timeout': 300,
    'connectTimeout': 15,
  },
  dnsSettings: MClient.dnsOf(MClient.dohProvider),
);

final googleClientProvider = Provider<GoogleClient?>(
  (ref) => GoogleClient.of(isIos: isIOS),
);

Future<T> readKept<T>(Ref ref, FutureProvider<T> provider) async {
  try {
    return await ref.read(provider.future);
  } catch (_) {
    if (ref.mounted) ref.invalidate(provider);
    rethrow;
  }
}

/// Kept alive so digest auth reuses the server's challenge
final syncStorageProvider = FutureProvider<SyncStorage>((ref) async {
  ref.keepAlive();
  final kind = ref.watch(
    synchingProvider(syncId: 1).select((p) => (p.storage, p.server)),
  );
  if (kind.$1 == SyncPreference.googleDrive) {
    final client = ref.read(googleClientProvider);
    final signIn = await DriveSignIn.load();
    if (client == null || signIn == null) throw signInAgain;
    final http = storageHttpClient();
    return DriveStorage(DriveTokens(client, signIn.refreshToken, http), http);
  }
  final signIn = await WebDavSignIn.load();
  if (signIn == null) throw const StorageRefused(StorageProblem.signIn);
  return webDavStorage(signIn);
}, retry: _once);

final syncStorageDeviceProvider = FutureProvider<({String id, String name})>((
  ref,
) async {
  ref.keepAlive();
  return (id: await storageDeviceId(), name: await thisDeviceName());
}, retry: _once);

Duration? _once(int attempts, Object error) => null;

final storageNamesProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  ref.watch(synchingProvider(syncId: 1).select((p) => p.lastSync));
  final store = await readKept(ref, syncStorageStoreProvider);
  final device = await readKept(ref, syncStorageDeviceProvider);
  return {device.name, ...StorageSync.namesIn(store.store)}.toList();
});

final storageDevicesProvider = FutureProvider.autoDispose<List<StorageDevice>>(
  (ref) async => (await openStorageSync(ref)).devices(),
  retry: (_, _) => null,
);

String storageProblemText(AppLocalizations l10n, String problem) =>
    switch (StorageProblem.values.asNameMap()[problem]) {
      StorageProblem.certificate => l10n.storage_certificate,
      StorageProblem.signIn => l10n.storage_sign_in,
      StorageProblem.forbidden => l10n.storage_forbidden,
      StorageProblem.notFound => l10n.storage_not_found,
      StorageProblem.notStorage => l10n.storage_not_webdav,
      StorageProblem.conflict => l10n.storage_conflict,
      StorageProblem.locked => l10n.storage_locked,
      StorageProblem.full => l10n.storage_full,
      StorageProblem.expired => l10n.drive_signed_out,
      StorageProblem.notSignedIn => l10n.drive_not_signed_in,
      StorageProblem.busy => l10n.drive_busy,
      StorageProblem.other || null => l10n.storage_other,
    };

Future<StorageSync> openStorageSync(Ref ref) async {
  final storage = await readKept(ref, syncStorageProvider);
  final device = await readKept(ref, syncStorageDeviceProvider);
  final store = await readKept(ref, syncStorageStoreProvider);
  return StorageSync(
    storage: storage,
    store: store.store,
    deviceId: device.id,
    deviceName: device.name,
  );
}
