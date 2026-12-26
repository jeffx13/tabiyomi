import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:mangayomi_sync/mangayomi_sync.dart';

import 'database.dart';
import 'log.dart';
import 'native/api/host.dart';

class PendingPairing {
  PendingPairing._(this.id, this.deviceName, this.fingerprint, this.address);

  final String id;
  final String deviceName;
  final String fingerprint;
  final String address;
  final _answer = Completer<bool>();

  Map<String, Object?> toJson() => {
    'id': id,
    'deviceName': deviceName,
    'fingerprint': fingerprint,
    'address': address,
  };
}

sealed class ServerEvent {
  const ServerEvent();
}

class PairingRequested extends ServerEvent {
  const PairingRequested(this.pairing);
  final PendingPairing pairing;
}

class DevicePaired extends ServerEvent {
  const DevicePaired(this.device);
  final PairedDevice device;
}

class PairingRefused extends ServerEvent {
  const PairingRefused(this.pairing);
  final PendingPairing pairing;
}

class DeviceSynced extends ServerEvent {
  const DeviceSynced(this.fingerprint, this.at);
  final String fingerprint;
  final int at;
}

class SyncServer {
  SyncServer._(
    this._host,
    this._database,
    this._engine,
    this.identity,
    this._advertise,
    this._log,
    this._clock,
    this.backups,
  );

  static const defaultPort = 53319;

  static const pairingWindow = Duration(minutes: 5);

  static const responseTimeout = Duration(minutes: 2);

  static const maxBodyBytes = 25 * 1024 * 1024;

  final ServerHost _host;
  final ServerDatabase _database;
  final SyncEngine _engine;
  final ServerIdentity identity;
  final List<String> _advertise;
  final Log _log;
  final int Function() _clock;

  final BackupShelf? backups;
  final _events = StreamController<ServerEvent>.broadcast();
  final _pending = <String, PendingPairing>{};

  final _replaced = <String, PairedDevice>{};
  final _stopped = Completer<void>();
  var _nextPairing = 0;
  PairingInvite? _invite;
  DateTime? _inviteExpires;

  static Future<SyncServer> start({
    required ServerDatabase database,
    required ServerIdentity identity,
    String address = '0.0.0.0',
    int port = defaultPort,
    List<String> advertise = const [],
    bool allowPublicNetworks = false,
    Log log = const Log.silent(),
    int Function()? clock,
    BackupShelf? backups,
  }) async {
    final now = clock ?? () => DateTime.now().millisecondsSinceEpoch;
    final host = await ServerHost.start(
      options: HostOptions(
        identity: identity,
        address: address,
        port: port,
        paired: [for (final device in database.devices()) device.fingerprint],
        allowPublicNetworks: allowPublicNetworks,
        maxBodyBytes: maxBodyBytes,
        responseTimeoutSeconds: responseTimeout.inSeconds,
      ),
    );
    final server = SyncServer._(
      host,
      database,
      SyncEngine(database.store, clock: now),
      identity,
      advertise,
      log,
      now,
      backups,
    );
    // Not cancelled, stopping the host ends the stream from Rust
    host.requests().listen(
      server._onRequest,
      onError: (Object error, StackTrace stack) =>
          log.error('Request stream failed', error, stack),
      onDone: server._stopped.complete,
    );
    log.info(
      'Listening on $address:${host.port()} '
      '(fingerprint ${identity.fingerprint})',
    );
    return server;
  }

  int get port => _host.port();

  Stream<ServerEvent> get events => _events.stream;

  List<PendingPairing> get pending => List.unmodifiable(_pending.values);

  static const noAddressWarning =
      'No address devices can reach: start the server with '
      '--advertise https://host:port';

  PairingInvite? get invite {
    final expires = _inviteExpires;
    if (expires != null && DateTime.now().isAfter(expires)) {
      _invite = _inviteExpires = null;
    }
    return _invite;
  }

  DateTime? get inviteExpires => invite == null ? null : _inviteExpires;

  Future<PairingInvite> openPairing({Duration lasting = pairingWindow}) async {
    // Await first, or overlapping calls can leave a code the host doesn't hold
    final local = [
      for (final address in await localAddresses()) 'https://$address:$port',
    ];
    final code = newPairingCode();
    _host.openPairing(code: code, lastingSeconds: lasting.inSeconds);
    _invite = PairingInvite(
      addresses: [
        ..._advertise,
        for (final address in local)
          if (!_advertise.contains(address)) address,
      ],
      fingerprint: identity.fingerprint,
      code: code,
    );
    _inviteExpires = DateTime.now().add(lasting);
    _log.info('Pairing open for ${lasting.inMinutes} min');
    if (_invite!.addresses.isEmpty) _log.info(noAddressWarning);
    return _invite!;
  }

  void closePairing() {
    _host.closePairing();
    _invite = _inviteExpires = null;
    for (final pairing in _pending.values.toList()) {
      answer(pairing.id, accept: false);
    }
  }

  bool answer(String id, {required bool accept}) {
    final pairing = _pending.remove(id);
    if (pairing == null || pairing._answer.isCompleted) return false;
    pairing._answer.complete(accept);
    return true;
  }

  List<PairedDevice> devices() => _database.devices();

  bool forget(String fingerprint) {
    _host.revokePeer(fingerprint: fingerprint);
    final removed = _database.removeDevice(fingerprint);
    if (removed) _log.info('Forgot device $fingerprint');
    return removed;
  }

  Future<void> stop() async {
    closePairing();
    await _host.stop();
    await _stopped.future;
    await _events.close();
  }

  Future<void> _onRequest(IncomingRequest request) async {
    Answer response;
    try {
      final deviceName = request.pairingDeviceName;
      if (deviceName == '') {
        // Empty name means too many wrong codes, no device can have it
        _log.info('Pairing closed after too many wrong codes');
        closePairing();
        response = _plain(403);
      } else {
        response = deviceName != null
            ? await _pair(request, deviceName)
            : await _sync(request);
      }
    } catch (error, stack) {
      _log.error('Request from ${request.peerAddress} failed', error, stack);
      response = _plain(500);
    }
    final delivered = _host.respond(id: request.id, answer: response);
    final replaced = response.approvePeer
        ? _replaced.remove(request.peerFingerprint)
        : null;
    if (!delivered && response.approvePeer) {
      // The device never got the yes, restore any previous pairing
      if (replaced != null) {
        _database.addDevice(replaced);
      } else {
        _database.removeDevice(request.peerFingerprint);
      }
      _log.info(
        'Dropped the pairing from ${request.peerAddress}: it left before '
        'hearing the answer',
      );
    }
  }

  Future<Answer> _sync(IncomingRequest request) async {
    final fingerprint = request.peerFingerprint;
    // `forget` can run in another process, so check the database
    if (!_database.hasDevice(fingerprint)) {
      _host.revokePeer(fingerprint: fingerprint);
      return _plain(403);
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(request.body));
    } on FormatException {
      return _plain(400);
    }
    try {
      final backups = this.backups;
      if (backups != null && json is Map && json['backup'] != null) {
        final answer = await backups.handle(
          json['backup'],
          device: fingerprint,
          deviceName: _database
              .devices()
              .firstWhere((d) => d.fingerprint == fingerprint)
              .name,
        );
        return _json(200, {'backup': answer});
      }
      // Check backup first, backup requests are also marked as probes
      if (isStatusProbe(json)) return _json(200, const <String, Object>{});
      final response = {..._engine.handle(json), syncHostNameKey: hostName};
      final at = _clock();
      _database.deviceSynced(fingerprint, at);
      _events.add(DeviceSynced(fingerprint, at));
      _log.fine('Synced ${request.peerAddress} ($fingerprint)');
      return _json(200, response);
    } on SyncRequestInvalid catch (invalid) {
      _log.info(
        'Refused a sync from ${request.peerAddress}: ${invalid.message}',
      );
      return _json(400, {'error': invalid.message});
    }
  }

  Future<Answer> _pair(IncomingRequest request, String deviceName) async {
    final pairing = PendingPairing._(
      '${++_nextPairing}',
      deviceName.trim(),
      request.peerFingerprint,
      request.peerAddress,
    );
    _pending[pairing.id] = pairing;
    _invite = _inviteExpires = null;
    _log.info(
      'Pairing request from "${pairing.deviceName}" at ${pairing.address}',
    );
    _events.add(PairingRequested(pairing));

    final accepted = await pairing._answer.future.timeout(
      responseTimeout - const Duration(seconds: 5),
      onTimeout: () {
        _pending.remove(pairing.id);
        return false;
      },
    );
    if (!accepted) {
      _log.info('Pairing with "${pairing.deviceName}" refused');
      _events.add(PairingRefused(pairing));
      return _plain(403);
    }
    // Save before accepting, so a restart keeps the device
    final device = PairedDevice(
      fingerprint: pairing.fingerprint,
      name: pairing.deviceName,
      pairedAt: _clock(),
    );
    final earlier = _database
        .devices()
        .where((d) => d.fingerprint == device.fingerprint)
        .firstOrNull;
    if (earlier != null) _replaced[device.fingerprint] = earlier;
    _database.addDevice(device);
    // Don't close a newer pairing window the admin opened meanwhile
    if (_invite == null) _host.closePairing();
    _log.info('Paired "${device.name}" (${device.fingerprint})');
    _events.add(DevicePaired(device));
    return Answer(
      status: 200,
      body: utf8.encode(jsonEncode({syncHostNameKey: hostName})),
      approvePeer: true,
    );
  }

  static const hostName = 'sync server';

  static final _empty = Uint8List(0);

  static Answer _json(int status, Object body) => Answer(
    status: status,
    body: utf8.encode(jsonEncode(body)),
    approvePeer: false,
  );

  static Answer _plain(int status) =>
      Answer(status: status, body: _empty, approvePeer: false);
}
