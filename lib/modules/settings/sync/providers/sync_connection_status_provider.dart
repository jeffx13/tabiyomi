import 'package:mangayomi/providers/sync_providers.dart';
import 'package:mangayomi/models/sync_preference.dart';
import 'package:mangayomi/services/sync/sync_transport.dart';
import 'package:mangayomi/services/sync_host/sync_secrets.dart';
import 'package:mangayomi/src/rust/api/sync_host.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sync_connection_status_provider.g.dart';

enum SyncConnectionStatus {
  notConfigured,
  checking,
  connected,
  unauthorized,
  unreachable,
}

@riverpod
class SyncConnectionState extends _$SyncConnectionState {
  @override
  SyncConnectionStatus build({required int syncId}) {
    ref.watch(
      synchingProvider(syncId: syncId).select(
        (p) => (
          p.storage,
          p.hostFingerprint,
          p.hostFingerprint == null ? p.server : null,
        ),
      ),
    );
    return _status(ref.read(synchingProvider(syncId: syncId)));
  }

  void recheck() => state = _status(ref.read(synchingProvider(syncId: syncId)));

  SyncConnectionStatus _status(SyncPreference prefs) {
    if (prefs.server == SyncPreference.thisDeviceHost) {
      return SyncConnectionStatus.connected;
    }
    final fingerprint = prefs.hostFingerprint;
    if (fingerprint == null) return SyncConnectionStatus.notConfigured;
    _checkHost(prefs.peerAddresses, fingerprint);
    return SyncConnectionStatus.checking;
  }

  Future<void> _checkHost(List<String> addresses, String fingerprint) async {
    SyncConnectionStatus result;
    try {
      if (addresses.isEmpty) throw StateError('No host address');
      final identity = await SyncSecrets().identity();
      await PeerSyncTransport.trying(
        addresses,
        (address) => SyncPeerClient(
          identity: identity,
          baseUrl: address,
          hostFingerprint: fingerprint,
          timeoutSeconds: 6,
        ),
        // since stops hosts without probe from sending everything
      ).postSync({'since': _maxSafeInteger, 'probe': true});
      result = SyncConnectionStatus.connected;
    } on SyncRefused {
      result = SyncConnectionStatus.unauthorized;
    } catch (_) {
      result = SyncConnectionStatus.unreachable;
    }
    if (ref.mounted) state = result;
  }

  static const _maxSafeInteger = 9007199254740991;
}
