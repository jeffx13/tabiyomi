import 'dart:async';
import 'dart:convert';

typedef RemoteWebViewRequestHandler = Future<Object?> Function(
  String method,
  Map<String, dynamic> params,
);

class RemoteWebViewException implements Exception {
  RemoteWebViewException(this.message);

  final String message;

  @override
  String toString() => 'RemoteWebViewException: $message';
}

class RemoteWebViewChannel {
  RemoteWebViewChannel({required this._send});

  final void Function(String) _send;
  final _pending = <int, Completer<Object?>>{};
  int _nextId = 1;
  bool _closed = false;

  RemoteWebViewRequestHandler? onRequest;

  bool get isClosed => _closed;

  Future<Object?> request(String method, Map<String, Object?> params) {
    if (_closed) {
      return Future.error(RemoteWebViewException('Channel is closed'));
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _write({'type': 'req', 'id': id, 'method': method, 'params': params});
    return completer.future;
  }

  void event(String method, Map<String, Object?> params) {
    if (_closed) return;
    _write({'type': 'evt', 'method': method, 'params': params});
  }

  void receive(String text) {
    final Map<String, dynamic> message;
    try {
      message = jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (message['type']) {
      case 'res':
        final completer = _pending.remove((message['id'] as num?)?.toInt());
        if (completer == null) return;
        final error = message['error'];
        if (error != null) {
          completer.completeError(RemoteWebViewException(error.toString()));
        } else {
          completer.complete(message['result']);
        }
      case 'req':
        final id = message['id'];
        final method = message['method'] as String?;
        if (id == null || method == null) return;
        final params =
            (message['params'] as Map?)?.cast<String, dynamic>() ?? const {};
        unawaited(_answer(id, method, params));
    }
  }

  Future<void> _answer(
    Object id,
    String method,
    Map<String, dynamic> params,
  ) async {
    final handler = onRequest;
    try {
      if (handler == null) {
        throw RemoteWebViewException('No handler for $method');
      }
      final result = await handler(method, params);
      _write({'type': 'res', 'id': id, 'result': result});
    } catch (error) {
      _write({
        'type': 'res',
        'id': id,
        'error': error is RemoteWebViewException
            ? error.message
            : error.toString(),
      });
    }
  }

  void close([Object? reason]) {
    if (_closed) return;
    _closed = true;
    final pending = _pending.values.toList();
    _pending.clear();
    for (final completer in pending) {
      completer.completeError(
        RemoteWebViewException(reason?.toString() ?? 'Channel closed'),
      );
    }
  }

  void _write(Map<String, Object?> message) {
    if (_closed) return;
    _send(jsonEncode(message));
  }
}
