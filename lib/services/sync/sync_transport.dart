import 'dart:convert';

import 'package:mangayomi_sync/mangayomi_sync.dart';
import 'package:mangayomi/src/rust/api/sync_host.dart';

abstract interface class SyncTransport {
  Future<Map<String, dynamic>> postSync(Map<String, dynamic> body);
}

class SyncRefused implements Exception {
  SyncRefused(this.status, [this.reason]);

  factory SyncRefused.fromBody(int status, List<int> body) {
    String? reason;
    try {
      final json = jsonDecode(utf8.decode(body));
      if (json is Map && json['error'] is String) reason = json['error'];
    } on FormatException catch (_) {}
    return SyncRefused(status, reason);
  }

  final int status;

  final String? reason;

  bool get invalidRequest => status == 400;

  String describe(Map<String, dynamic> body) {
    final reason = this.reason;
    if (reason == null) return 'HTTP $status';
    final match = RegExp(r'^(\w+)\[(\d+)\]\.(\w+)$').firstMatch(reason);
    if (match == null) return reason;
    final rows = body[match[1]];
    final index = int.parse(match[2]!);
    if (rows is! List || index >= rows.length) return reason;
    final row = rows[index];
    final name = row is Map
        ? (row['name'] ?? row['title'] ?? row['chapterName'])
        : null;
    return name is String && name.isNotEmpty ? '"$name" (${match[3]})' : reason;
  }

  @override
  String toString() =>
      'SyncRefused: HTTP $status${reason == null ? '' : ', $reason'}';
}

class SyncHostUnreachable implements Exception {
  SyncHostUnreachable(this.cause);

  final Object cause;

  @override
  String toString() => 'SyncHostUnreachable: $cause';
}

class PeerSyncTransport implements SyncTransport {
  PeerSyncTransport(SyncPeerClient client) : this.trying([''], (_) => client);

  PeerSyncTransport.trying(this._addresses, this._connect, {this.onReached})
    : assert(_addresses.isNotEmpty);

  final List<String> _addresses;
  final SyncPeerClient Function(String address) _connect;
  final void Function(String address)? onReached;
  final _clients = <String, SyncPeerClient>{};
  var _current = 0;

  @override
  Future<Map<String, dynamic>> postSync(Map<String, dynamic> body) async {
    final bytes = utf8.encode(jsonEncode(body));
    Object? failure;
    StackTrace? failureStack;
    for (var tried = 0; tried < _addresses.length; tried++) {
      final index = (_current + tried) % _addresses.length;
      final address = _addresses[index];
      final SyncPeerResponse response;
      try {
        response = await (_clients[address] ??= _connect(
          address,
        )).sendSync(body: bytes);
      } catch (error, stack) {
        // An unpaired device is refused on connect
        if ('$error'.contains('AccessDenied')) {
          Error.throwWithStackTrace(SyncRefused(403, '$error'), stack);
        }
        failure = error;
        failureStack = stack;
        continue;
      }
      if (index != _current) {
        _current = index;
        onReached?.call(address);
      }
      if (response.status != 200) {
        throw SyncRefused.fromBody(response.status, response.body);
      }
      return jsonDecode(utf8.decode(response.body)) as Map<String, dynamic>;
    }
    // The certificate changed since pairing, the host was set up again
    final changed = '$failure'.contains('ApplicationVerificationFailure');
    Error.throwWithStackTrace(
      changed ? SyncRefused(403, '$failure') : SyncHostUnreachable(failure!),
      failureStack!,
    );
  }
}

class LocalSyncTransport implements SyncTransport {
  LocalSyncTransport(this._engine);

  final SyncEngine _engine;

  @override
  Future<Map<String, dynamic>> postSync(Map<String, dynamic> body) async {
    // JSON round trip, so no objects are shared with the host
    final request = jsonDecode(jsonEncode(body));
    try {
      return jsonDecode(jsonEncode(_engine.handle(request)))
          as Map<String, dynamic>;
    } on SyncRequestInvalid catch (invalid, stack) {
      Error.throwWithStackTrace(SyncRefused(400, invalid.message), stack);
    }
  }
}
