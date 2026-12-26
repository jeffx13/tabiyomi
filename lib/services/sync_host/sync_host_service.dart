import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:mangayomi_sync/mangayomi_sync.dart';
import 'package:mangayomi/services/sync_host/sync_secrets.dart';
import 'package:mangayomi/src/rust/api/sync_host.dart';
import 'package:mangayomi/utils/error_toast.dart';

class PairingRequest {
  const PairingRequest({
    required this.deviceName,
    required this.fingerprint,
    required this.address,
  });

  final String deviceName;
  final String fingerprint;
  final String address;
}

class SyncHostService {
  SyncHostService._(
    this._host,
    this._engine,
    this._secrets,
    this._approve,
    this.identity,
    this._usualPort, {
    this.name,
    this.onPaired,
    this.onPairingClosed,
    this.onSynced,
    this.onServed,
    this.backups,
    this.onBackupsChanged,
  });

  static const defaultPort = 53319;

  static const pairingWindow = Duration(minutes: 5);

  static const responseTimeout = Duration(minutes: 2);

  static const maxBodyBytes = 25 * 1024 * 1024;

  final SyncHost _host;
  final SyncEngine _engine;
  final SyncSecrets _secrets;
  final Future<bool> Function(PairingRequest request) _approve;
  final SyncIdentity identity;

  final String? name;

  final int _usualPort;

  final void Function(PairedDevice device)? onPaired;

  final void Function()? onPairingClosed;

  final void Function()? onSynced;

  final void Function()? onServed;

  final BackupShelf? backups;

  final void Function()? onBackupsChanged;
  final _stopped = Completer<void>();

  static Future<SyncHostService> start({
    required SyncEngine engine,
    required SyncSecrets secrets,
    required Future<bool> Function(PairingRequest request) approve,
    String? name,
    void Function(PairedDevice device)? onPaired,
    void Function()? onPairingClosed,
    void Function()? onSynced,
    void Function()? onServed,
    BackupShelf? backups,
    void Function()? onBackupsChanged,
  }) async {
    final identity = await secrets.identity();
    final paired = [
      for (final device in await secrets.pairedDevices()) device.fingerprint,
    ];
    final saved = await secrets.hostPort();
    final preferred = saved ?? defaultPort;

    Future<SyncHost> listen(int port) => SyncHost.start(
      config: SyncHostConfig(
        identity: identity,
        address: '0.0.0.0',
        port: port,
        paired: paired,
        allowPublicNetworks: false,
        maxBodyBytes: maxBodyBytes,
        responseTimeoutSeconds: responseTimeout.inSeconds,
      ),
    );

    SyncHost host;
    try {
      host = await listen(preferred);
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'sync_host');
      host = await listen(0);
    }
    // Save only the first port, paired devices look for the host there
    if (saved == null) await secrets.saveHostPort(host.port());

    final service = SyncHostService._(
      host,
      engine,
      secrets,
      approve,
      identity,
      saved ?? host.port(),
      name: name,
      onPaired: onPaired,
      onPairingClosed: onPairingClosed,
      onSynced: onSynced,
      onServed: onServed,
      backups: backups,
      onBackupsChanged: onBackupsChanged,
    );
    // Cancelling this before the host stops hangs forever
    host.requests().listen(
      service._onRequest,
      onError: (Object error, StackTrace stack) =>
          recordError(error, stack: stack, source: 'sync_host'),
      onDone: service._stopped.complete,
    );
    return service;
  }

  int get port => _host.port();

  int? get takenPort =>
      _usualPort != 0 && port != _usualPort ? _usualPort : null;

  Future<PairingInvite> openPairing({String? code}) async {
    code ??= newPairingCode();
    _host.openPairing(code: code, lastingSeconds: pairingWindow.inSeconds);
    final local = await localAddresses();
    return PairingInvite(
      addresses: [
        for (final listens in [port, ?takenPort])
          for (final address in local) 'https://$address:$listens',
      ],
      fingerprint: identity.fingerprint,
      code: code,
    );
  }

  void closePairing() => _host.closePairing();

  Future<void> forget(String fingerprint) async {
    _host.revokePeer(fingerprint: fingerprint);
    await _secrets.removePairedDevice(fingerprint);
  }

  Future<void> stop() async {
    await _host.stop();
    await _stopped.future;
  }

  Future<void> _onRequest(SyncHostRequest request) async {
    SyncHostResponse response;
    try {
      response = switch (request.kind) {
        SyncHostRequestKind_Sync() => await _sync(request),
        SyncHostRequestKind_Pair(deviceName: '') => _pairingClosed(),
        SyncHostRequestKind_Pair(:final deviceName) => await _pair(
          request,
          deviceName,
        ),
      };
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'sync_host');
      response = _plain(500);
    }
    _host.respond(id: request.id, response: response);
  }

  Future<SyncHostResponse> _sync(SyncHostRequest request) async {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(request.body));
    } on FormatException {
      return _plain(400);
    }
    final probe = isStatusProbe(json);
    if (!probe) onServed?.call();
    final backups = this.backups;
    if (backups != null && json is Map && json['backup'] != null) {
      return _backup(backups, json['backup'], request.peerFingerprint);
    }
    if (probe) {
      return SyncHostResponse(
        status: 200,
        body: utf8.encode('{}'),
        approvePeer: false,
      );
    }
    try {
      final response = _engine.handle(json);
      onSynced?.call();
      return SyncHostResponse(
        status: 200,
        body: utf8.encode(jsonEncode({...response, syncHostNameKey: ?name})),
        approvePeer: false,
      );
    } on SyncRequestInvalid catch (invalid) {
      return _refused(invalid);
    }
  }

  Future<SyncHostResponse> _backup(
    BackupShelf backups,
    Object request,
    String fingerprint,
  ) async {
    final device = (await _secrets.pairedDevices())
        .where((d) => d.fingerprint == fingerprint)
        .firstOrNull;
    try {
      final answer = await backups.handle(
        request,
        device: fingerprint,
        deviceName: device?.name ?? '',
      );
      if (request is Map && request['op'] == 'put' && answer['done'] == true) {
        onBackupsChanged?.call();
      }
      return SyncHostResponse(
        status: 200,
        body: utf8.encode(jsonEncode({'backup': answer})),
        approvePeer: false,
      );
    } on SyncRequestInvalid catch (invalid) {
      return _refused(invalid);
    }
  }

  Future<SyncHostResponse> _pair(
    SyncHostRequest request,
    String deviceName,
  ) async {
    final accepted = await _approve(
      PairingRequest(
        deviceName: deviceName,
        fingerprint: request.peerFingerprint,
        address: request.peerAddress,
      ),
    );
    if (!accepted) return _plain(403);
    // Save before accepting, so a restart keeps the device
    final device = PairedDevice(
      fingerprint: request.peerFingerprint,
      name: deviceName,
      pairedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _secrets.addPairedDevice(device);
    onPaired?.call(device);
    return SyncHostResponse(
      status: 200,
      body: name == null
          ? Uint8List(0)
          : utf8.encode(jsonEncode({syncHostNameKey: name})),
      approvePeer: true,
    );
  }

  SyncHostResponse _pairingClosed() {
    onPairingClosed?.call();
    return _plain(403);
  }

  static SyncHostResponse _refused(SyncRequestInvalid invalid) =>
      SyncHostResponse(
        status: 400,
        body: utf8.encode(jsonEncode({'error': invalid.message})),
        approvePeer: false,
      );

  static SyncHostResponse _plain(int status) =>
      SyncHostResponse(status: status, body: Uint8List(0), approvePeer: false);
}
