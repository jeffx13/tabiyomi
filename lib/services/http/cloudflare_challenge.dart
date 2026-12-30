import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/http.dart' show BaseRequest, BaseResponse;
import 'package:http/io_client.dart';
import 'package:mangayomi/eval/source_deadline.dart';
import 'package:mangayomi/services/http/cf_proxy_store.dart';
import 'package:mangayomi/services/http/request_headers.dart';
import 'package:mangayomi/services/http/site_cookies.dart';
import 'package:mangayomi/services/http/source_answers.dart';
import 'package:mangayomi/services/http/webview_address.dart';
import 'package:mangayomi/utils/error_toast.dart';

@visibleForTesting
Duration cfProxyConnectLimit = const Duration(seconds: 5);

Future<bool> passSiteCheck(BaseRequest request, BaseResponse response) {
  // Report now, the solve may outlast the caller's wait
  hearAnswer(answerOf(response, alert: false));
  sourceAnswered();
  return solveOncePerHost(request.url.host, () => _solve(request));
}

final Map<String, Future<bool>> _solving = {};

@visibleForTesting
Future<bool> solveOncePerHost(String host, Future<bool> Function() solve) =>
    _solving[host] ??= solve().whenComplete(() {
      _solving.remove(host);
    });

Future<bool> _solve(BaseRequest request) async {
  final url = '${request.url}';
  final proxyUrl = CfProxyStore.url.trim();
  if (proxyUrl.isNotEmpty && await solveWithCfProxy(proxyUrl, url)) {
    return true;
  }

  if (Platform.isLinux) return false;
  if (proxyUrl.isNotEmpty) sourceAnswered();
  try {
    final res = await http.post(
      Uri.parse('http://localhost:$cfPort/resolve_cf'),
      headers: webviewServerHeaders,
      body: jsonEncode({
        'url': url,
        'refused': clearanceIn(request.headers[HttpHeaders.cookieHeader]),
      }),
    );
    if (res.statusCode != 200) return false;
    return (jsonDecode(res.body) as Map<String, dynamic>)['result'] as bool;
  } catch (e, stackTrace) {
    recordError(e, stack: stackTrace, source: 'm_client');
    return false;
  }
}

Future<bool> solveWithCfProxy(String proxyUrl, String targetUrl) async {
  final client = IOClient(
    HttpClient()..connectionTimeout = cfProxyConnectLimit,
  );
  try {
    final res = await client
        .post(
          Uri.parse(proxyUrl),
          headers: {HttpHeaders.contentTypeHeader: 'application/json'},
          body: jsonEncode({
            'cmd': 'request.get',
            'url': targetUrl,
            'maxTimeout': 45000,
          }),
        )
        .timeout(const Duration(seconds: 50));
    final data = res.statusCode == 200
        ? jsonDecode(res.body) as Map<String, dynamic>
        : null;
    if (data?['status'] != 'ok') {
      throw StateError(
        'the bypass proxy answered ${res.statusCode}: '
        '${data?['message'] ?? 'no solution'}',
      );
    }

    final solution = data!['solution'] as Map<String, dynamic>?;
    if (solution == null) return false;

    final cookieList = (solution['cookies'] as List?) ?? [];
    final cookie = cookieList
        .whereType<Map>()
        .map((c) => "${c['name']}=${c['value']}")
        .join('; ');
    if (cookie.isEmpty) return false;

    final ua = (solution['userAgent'] as String?) ?? '';
    // The app may be signed in there while the proxy's browser is not
    await SiteCookies.keep(targetUrl, ua, null, cookie: cookie, beside: true);
    return true;
  } catch (e, stackTrace) {
    recordError(e, stack: stackTrace, source: 'cf_proxy');
    return false;
  } finally {
    client.close();
  }
}
