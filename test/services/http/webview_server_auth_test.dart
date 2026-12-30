import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/http/webview_address.dart';
import 'package:mangayomi/services/http/webview_server.dart';

void main() {
  setUp(() async {
    cfPort = 0;
    await webviewServer();
  });
  tearDown(stopwebviewServer);

  Future<int> post(
    String path,
    Map<String, String> headers, {
    Object body = const {'x': 1},
  }) async {
    final client = HttpClient();
    final request = await client.postUrl(
      Uri.parse('http://127.0.0.1:$cfPort$path'),
    );
    headers.forEach(request.headers.set);
    request.write(jsonEncode(body));
    final response = await request.close();
    await response.drain<void>();
    client.close();
    return response.statusCode;
  }

  test('both webview endpoints refuse a request without the token', () async {
    for (final path in ['/resolve_cf', '/evaluateJavascriptViaWebview']) {
      expect(await post(path, {'content-type': 'text/plain'}), 403);
      expect(await post(path, {'x-mangayomi-webview-token': 'guess'}), 403);
    }
  });

  test('a request with the token reaches the handler', () async {
    expect(await post('/resolve_cf', webviewServerHeaders), 400);
  });

  test('a check that is asked to be solved gets an answer', () async {
    Future<int> solve() => post(
      '/resolve_cf',
      webviewServerHeaders,
      body: {'url': 'https://a.example/'},
    ).timeout(const Duration(seconds: 5));
    expect(await solve(), 400);
    expect(await solve(), 400);
  });

  test('a socket taken without a word is listened on again', () async {
    final port = cfPort;
    await debugCutOffWebviewServer();
    await expectLater(
      post('/resolve_cf', webviewServerHeaders),
      throwsA(isA<Exception>()),
    );
    await keepWebviewServer();
    expect(cfPort, port);
    expect(await post('/resolve_cf', webviewServerHeaders), 400);
  });

  test('told of a lost socket twice, it listens again once', () async {
    final port = cfPort, headers = {...webviewServerHeaders};
    final taken = webviewServerSocket!;
    await taken.close(force: true);
    await Future.wait([keepWebviewServer(), keepWebviewServer()]);
    expect(cfPort, port);
    expect(webviewServerHeaders, headers);
    expect(await post('/resolve_cf', webviewServerHeaders), 400);
  });

  test('a socket the system took is listened on again', () async {
    final port = cfPort;
    final taken = webviewServerSocket!;
    await taken.close(force: true);
    while (identical(webviewServerSocket, taken)) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(cfPort, port);
    expect(await post('/resolve_cf', webviewServerHeaders), 400);
  });
}
