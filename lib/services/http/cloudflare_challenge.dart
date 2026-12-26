import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/services/http/cf_proxy_store.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/request_headers.dart';
import 'package:mangayomi/services/http/source_answers.dart';
import 'package:mangayomi/services/http/webview_server.dart';
import 'package:mangayomi/utils/error_toast.dart';

class ResolveCloudFlareChallenge extends RetryPolicy {
  @visibleForTesting
  static Duration cfProxyConnectLimit = const Duration(seconds: 5);

  bool showCloudFlareError;
  ResolveCloudFlareChallenge(this.showCloudFlareError);
  @override
  int get maxRetryAttempts => 2;
  @override
  Future<bool> shouldAttemptRetryOnResponse(BaseResponse response) async {
    if (!showCloudFlareError) return false;
    if (!isSiteCheck(response)) return false;
    // Report now, the solve may outlast the caller's wait
    hearAnswer(answerOf(response, alert: false));
    final url = response.request!.url.toString();
    return solveOncePerHost(
      response.request!.url.host,
      () => _solve(response, url),
    );
  }

  static final Map<String, Future<bool>> _solving = {};

  @visibleForTesting
  static Future<bool> solveOncePerHost(
    String host,
    Future<bool> Function() solve,
  ) => _solving[host] ??= solve().whenComplete(() {
    _solving.remove(host);
  });

  Future<bool> _solve(BaseResponse response, String url) async {
    final proxyUrl = CfProxyStore.url.trim();
    if (proxyUrl.isNotEmpty && await solveWithCfProxy(proxyUrl, url)) {
      return true;
    }

    if (Platform.isLinux) return false;
    try {
      return await http
          .post(
            Uri.parse('http://localhost:$cfPort/resolve_cf'),
            headers: webviewServerHeaders,
            body: jsonEncode({
              'url': url,
              'refused': clearanceIn(
                response.request?.headers[HttpHeaders.cookieHeader],
              ),
            }),
          )
          .then((res) {
            if (res.statusCode == 200) {
              final data = jsonDecode(res.body) as Map<String, dynamic>;
              return data['result'] as bool;
            }
            return false;
          });
    } catch (e, stackTrace) {
      recordError(e, stack: stackTrace, source: 'm_client');
      return false;
    }
  }
}

Future<bool> siteStillAsks(String url, {Map<String, String>? headers}) async {
  try {
    final answer = await MClient.init(showCloudFlareError: false)
        .get(Uri.parse(url), headers: headers)
        .timeout(const Duration(seconds: 10));
    return isSiteCheck(answer);
  } catch (_) {
    return true;
  }
}

Future<bool> solveWithCfProxy(String proxyUrl, String targetUrl) async {
  final client = IOClient(
    HttpClient()
      ..connectionTimeout = ResolveCloudFlareChallenge.cfProxyConnectLimit,
  );
  try {
    final res = await client
        .post(
          Uri.parse(proxyUrl),
          headers: {HttpHeaders.contentTypeHeader: 'application/json'},
          body: jsonEncode({
            'cmd': 'request.get',
            'url': targetUrl,
            'maxTimeout': 60000,
          }),
        )
        .timeout(const Duration(seconds: 70));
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
    await MClient.setCookie(targetUrl, ua, null, cookie: cookie);
    return true;
  } catch (e, stackTrace) {
    recordError(e, stack: stackTrace, source: 'cf_proxy');
    return false;
  } finally {
    client.close();
  }
}
