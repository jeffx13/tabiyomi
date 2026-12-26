// Never store the private key as plain text
import 'dart:convert';

import 'package:mangayomi_sync/mangayomi_sync.dart';
import 'package:mangayomi/services/secure_storage.dart';
import 'package:mangayomi/src/rust/api/sync_host.dart';

abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureSecretStore implements SecretStore {
  const SecureSecretStore();

  static const _storage = secureStorage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class SyncSecrets {
  SyncSecrets([this._store = const SecureSecretStore()]);

  final SecretStore _store;

  static const _identityKey = 'sync_identity';
  static const _pairedKey = 'sync_host_paired_devices';
  static const _portKey = 'sync_host_port';

  // Serialized, or two calls create two identities or lose list edits
  static Future<void> _queue = Future.value();

  static Future<T> _serial<T>(Future<T> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<SyncIdentity> identity() => _serial(_identity);

  Future<SyncIdentity> _identity() async {
    final stored = await _store.read(_identityKey);
    if (stored != null) {
      final json = jsonDecode(stored) as Map<String, dynamic>;
      final certificatePem = json['certificatePem'] as String;
      return SyncIdentity(
        privateKeyPem: json['privateKeyPem'] as String,
        certificatePem: certificatePem,
        // Recompute the fingerprint, don't trust the stored one
        fingerprint: syncFingerprintOfCertificate(
          certificatePem: certificatePem,
        ),
      );
    }
    final identity = await syncGenerateIdentity();
    await _store.write(
      _identityKey,
      jsonEncode({
        'privateKeyPem': identity.privateKeyPem,
        'certificatePem': identity.certificatePem,
      }),
    );
    return identity;
  }

  Future<List<PairedDevice>> pairedDevices() async {
    final stored = await _store.read(_pairedKey);
    if (stored == null) return const [];
    return [
      for (final json in jsonDecode(stored) as List)
        PairedDevice.fromJson(json as Map<String, dynamic>),
    ];
  }

  Future<void> addPairedDevice(PairedDevice device) => _serial(() async {
    final devices = await pairedDevices();
    await _savePaired([
      for (final known in devices)
        if (known.fingerprint != device.fingerprint) known,
      device,
    ]);
  });

  Future<void> removePairedDevice(String fingerprint) => _serial(() async {
    final devices = await pairedDevices();
    await _savePaired([
      for (final known in devices)
        if (known.fingerprint != fingerprint) known,
    ]);
  });

  Future<void> _savePaired(List<PairedDevice> devices) => _store.write(
    _pairedKey,
    jsonEncode([for (final device in devices) device.toJson()]),
  );

  Future<int?> hostPort() async =>
      int.tryParse(await _store.read(_portKey) ?? '');

  Future<void> saveHostPort(int port) => _store.write(_portKey, '$port');
}
