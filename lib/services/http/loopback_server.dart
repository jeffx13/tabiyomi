import 'dart:async';
import 'dart:io';

/// iOS can kill a suspended app's socket without telling the listener
Future<bool> stillServes(HttpServer server) async {
  final HttpClient client;
  final Uri url;
  try {
    client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 1);
    // Reading a closed server's port may throw
    url = Uri(
      scheme: 'http',
      host: server.address.isLoopback
          ? InternetAddress.loopbackIPv4.address
          : server.address.address,
      port: server.port,
      path: '/',
    );
  } catch (_) {
    return false;
  }
  try {
    final request = await client.headUrl(url);
    await request.close().timeout(const Duration(seconds: 2));
    return true;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}
