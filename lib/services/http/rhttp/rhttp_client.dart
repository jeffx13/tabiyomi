import 'dart:async';

import 'package:http/http.dart';
import 'package:mangayomi/services/http/rhttp/rhttp_settings.dart';
import 'package:mangayomi/src/rust/api/rhttp/client.dart' as rust;
import 'package:mangayomi/src/rust/api/rhttp/error.dart' as rust;
import 'package:mangayomi/src/rust/api/rhttp/http.dart' as rust;

class RhttpClient extends BaseClient {
  RhttpClient([this.settings = const ClientSettings()]) {
    _clientFor(_usualRedirects);
  }

  final ClientSettings settings;

  static const _usualRedirects = 5;

  final _clients = <int, rust.RequestClient>{};
  var _closed = false;

  rust.RequestClient _clientFor(int redirects) =>
      _clients[redirects] ??= rust.createClient(
        settings: settings.native(
          // Some sites redirect more than 5 times
          maxRedirects: redirects == _usualRedirects ? 10 : redirects,
        ),
      );

  @override
  Future<StreamedResponse> send(BaseRequest request) async {
    final url = request.url;
    final body = await request.finalize().toBytes();
    if (_closed) throw ClientException('The client is closed', url);
    try {
      final client = _clientFor(
        request.followRedirects ? request.maxRedirects : 0,
      );
      final cancel = rust.newCancelToken(client: client);
      if (request case Abortable(:final abortTrigger?)) {
        unawaited(
          abortTrigger.whenComplete(() => rust.cancelRequest(token: cancel)),
        );
      }
      final head = Completer<rust.HttpResponse>();
      Object? brokenOff;
      final bytes = rust.sendRequest(
        client: client,
        cancel: cancel,
        method: request.method,
        url: '$url',
        headers: [for (final e in request.headers.entries) (e.key, e.value)],
        body: body,
        onResponse: head.complete,
        onError: (error) =>
            head.isCompleted ? brokenOff = error : head.completeError(error),
      );
      final answer = await head.future;
      final headers = joinHeaders(answer.headers);
      return _Answer(
        () async* {
          yield* bytes;
          if (brokenOff case final error?) throw _told(error, url);
        }(),
        answer.statusCode,
        url: Uri.parse(answer.url),
        contentLength: int.tryParse(headers['content-length'] ?? ''),
        request: request,
        headers: headers,
        isRedirect:
            !request.followRedirects &&
            const {301, 302, 303, 307, 308}.contains(answer.statusCode),
      );
    } catch (error, stack) {
      Error.throwWithStackTrace(_told(error, url), stack);
    }
  }

  @override
  void close() {
    _closed = true;
    for (final client in _clients.values) {
      rust.closeClient(client: client);
      client.dispose();
    }
    _clients.clear();
  }
}

class _Answer extends StreamedResponse implements BaseResponseWithUrl {
  _Answer(
    super.stream,
    super.statusCode, {
    required this.url,
    super.contentLength,
    super.request,
    super.headers,
    super.isRedirect,
  });

  @override
  final Uri url;
}

ClientException _told(Object error, Uri url) => switch (error) {
  rust.RhttpError(problem: rust.RhttpProblem.calledOff) =>
    RequestAbortedException(url),
  rust.RhttpError(:final problem, :final detail) => RhttpException(
    switch (problem) {
      rust.RhttpProblem.timedOut => 'Request timed out',
      rust.RhttpProblem.redirects => 'Redirect error',
      rust.RhttpProblem.certificate => 'Invalid certificate',
      rust.RhttpProblem.connection => 'Connection error',
      _ => 'Request failed',
    },
    detail,
    url,
  ),
  _ => ClientException('$error', url),
};

class RhttpException extends ClientException {
  RhttpException(super.message, this.detail, super.uri);

  final String detail;

  @override
  String toString() => 'RhttpException: $message, uri=$uri ($detail)';
}

Map<String, String> joinHeaders(List<(String, String)> headers) {
  final map = <String, String>{};
  for (final (name, value) in headers) {
    final first = map[name];
    map[name] = first == null
        ? value
        : '$first${name.toLowerCase() == 'set-cookie' ? ',' : ', '}$value';
  }
  return map;
}
