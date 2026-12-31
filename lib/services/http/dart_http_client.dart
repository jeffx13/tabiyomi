import 'dart:async';
import 'dart:io';

import 'package:http/http.dart';
import 'package:http/io_client.dart';
import 'package:mangayomi/services/http/file_upload.dart';

Client createDartHttpClient({
  required Duration timeout,
  required Duration connectTimeout,
  bool verifyCertificates = true,
  bool noProxy = false,
  Future<List<String>> Function(String host)? resolver,
}) {
  final onBadCertificate = verifyCertificates ? null : (_) => true;
  final inner = HttpClient()
    ..connectionTimeout = connectTimeout
    ..badCertificateCallback = verifyCertificates ? null : (_, _, _) => true;
  if (noProxy) inner.findProxy = (_) => 'DIRECT';
  if (resolver != null) {
    inner.connectionFactory = (uri, proxyHost, proxyPort) {
      if (proxyHost != null) return Socket.startConnect(proxyHost, proxyPort!);
      return Future.value(
        ConnectionTask.fromSocket(
          _connectResolved(uri, resolver, onBadCertificate),
          () {},
        ),
      );
    };
  }
  return _HeaderTimeoutClient(IOClient(inner), timeout);
}

// For https the connection factory must return a secure socket
Future<Socket> _connectResolved(
  Uri uri,
  Future<List<String>> Function(String host) resolver,
  bool Function(X509Certificate)? onBadCertificate,
) async {
  final port = uri.port;
  final secure = uri.scheme == 'https';
  Object? lastError;
  for (final ip in await resolver(uri.host)) {
    try {
      final socket = await Socket.connect(InternetAddress(ip), port);
      return secure
          ? await SecureSocket.secure(
              socket,
              host: uri.host,
              onBadCertificate: onBadCertificate,
            )
          : socket;
    } on Object catch (e) {
      lastError = e;
    }
  }
  throw lastError ?? SocketException('No address for ${uri.host}');
}

class _HeaderTimeoutClient extends BaseClient {
  _HeaderTimeoutClient(this._inner, this._timeout);

  final Client _inner;
  final Duration _timeout;

  @override
  Future<StreamedResponse> send(BaseRequest request) {
    final answer = _inner.send(request);
    return request is FileUpload
        ? request.unlessStalled(answer, _timeout)
        : answer.timeout(_timeout);
  }

  @override
  void close() => _inner.close();
}
