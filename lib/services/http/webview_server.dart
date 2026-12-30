import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    as flutter_inappwebview;
import 'package:mangayomi/services/http/loopback_server.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/http/site_cookies.dart';
import 'package:mangayomi/services/http/source_answers.dart';
import 'package:mangayomi/services/http/webview_address.dart';
import 'package:mangayomi/services/remote_webview/remote_webview_host.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/localized_message.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:mangayomi/utils/web_view.dart';

HttpServer? _cfServer;

@visibleForTesting
HttpServer? get webviewServerSocket => _cfServer;

String _newWebviewBridgeToken() {
  final random = Random.secure();
  return List.generate(
    32,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

void _serveWebviews(HttpServer server) {
  server.listen(
    (HttpRequest request) {
      if (request.uri.path == RemoteWebViewHost.path) {
        unawaited(RemoteWebViewHost.accept(request, token: webviewBridgeToken));
      } else if (!RemoteWebViewHost.isAuthorized(
        request.headers,
        webviewBridgeToken,
      )) {
        request.response
          ..statusCode = HttpStatus.forbidden
          ..close();
      } else if (request.method == 'POST' &&
          request.uri.path == '/resolve_cf') {
        _handleResolveCf(request);
      } else if (request.method == 'POST' &&
          request.uri.path == '/evaluateJavascriptViaWebview') {
        _evaluateJavascriptViaWebview(request);
      } else {
        request.response
          ..statusCode = HttpStatus.notFound
          ..write('Not Found')
          ..close();
      }
    },
    onError: (e, st) {
      if (kDebugMode) {
        debugPrint("CF server listener error: $e\n$st");
      }
    },
    // iOS takes the socket of a suspended app
    onDone: () => unawaited(_bindCfAgain(server)),
    cancelOnError: false,
  );
}

Future<void> _bindCfAgain(HttpServer ended) async {
  if (identical(_cfServer, ended)) await _bindCf();
}

Future<void>? _bindingCf;

Future<void> _bindCf() =>
    _bindingCf ??= _bindCfOnce().whenComplete(() => _bindingCf = null);

Future<void> _bindCfOnce() async {
  try {
    _cfServer = await HttpServer.bind(InternetAddress.loopbackIPv4, cfPort);
    _serveWebviews(_cfServer!);
  } catch (e, stack) {
    recordError(e, stack: stack, source: 'm_client');
    _cfServer = null;
    cfPort = 0;
    await webviewServer();
  }
}

Future<void> keepWebviewServer() async {
  final server = _cfServer;
  if (server == null) return webviewServer();
  if (await stillServes(server) || !identical(server, _cfServer)) return;
  _cfServer = null;
  try {
    await server.close(force: true);
  } catch (_) {}
  await _bindCf();
}

@visibleForTesting
Future<void> debugCutOffWebviewServer() async {
  final server = _cfServer!;
  _cfServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  await _cfServer!.close(force: true);
  await server.close(force: true);
}

Future<void> webviewServer() async {
  try {
    _cfServer = await HttpServer.bind(InternetAddress.loopbackIPv4, cfPort);
    cfPort = _cfServer!.port;
    webviewBridgeToken = _newWebviewBridgeToken();
    _serveWebviews(_cfServer!);
  } catch (e, st) {
    if (kDebugMode) {
      debugPrint(
        "Couldn't start Cloudflare Resolution Webview Server: $e\n$st",
      );
    }
    botToast(
      localizedMessage(
        (l10n) => l10n.cloudflare_resolution_webview_server_start_failed,
      ),
    );
  }
}

Future<void> stopwebviewServer() async {
  final server = _cfServer;
  if (server == null) return;
  _cfServer = null;
  try {
    await server.close(force: true);
  } finally {
    cfPort = 0;
    webviewBridgeToken = '';
  }
}

Future<void> _handleResolveCf(HttpRequest request) async {
  try {
    final body = await utf8.decoder.bind(request).join();
    final data = jsonDecode(body) as Map<String, dynamic>;
    final url = data['url'] as String?;
    // Expired cf_clearance stays in the webview and proves no new solve
    final refused = data['refused'] as String?;

    if (url == null) {
      request.response
        ..statusCode = HttpStatus.badRequest
        ..write(jsonEncode({'error': 'Missing url parameter'}));
      unawaited(request.response.close());
      return;
    }

    final solved =
        !siteChecks.waitsForPerson(url) &&
        await _solveOncePerHost(url, refused);
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode({'result': solved}));
    unawaited(request.response.close());
  } catch (e) {
    request.response
      ..statusCode = HttpStatus.badRequest
      ..write(jsonEncode({'error': 'Invalid JSON'}));
    unawaited(request.response.close());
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

final _solvingInWebView = <String, Future<bool>>{};

Future<bool> _solveOncePerHost(String url, String? refused) {
  final host = Uri.parse(url).host;
  return _solvingInWebView[host] ??= _solveInWebView(url, refused).whenComplete(
    // Not an arrow, it would await the removed future, which is itself
    () {
      _solvingInWebView.remove(host);
    },
  );
}

Future<bool> _solveInWebView(String url, String? refused) async {
  int time = 0;
  bool gone = false;
  bool timeOut = false;
  bool solved = false;
  final webUri = flutter_inappwebview.WebUri(url);

  // Only this cookie proves a solve, the success id is always there
  Future<bool> hasClearanceCookie(
    flutter_inappwebview.InAppWebViewController? controller,
  ) async {
    try {
      final cookies = await flutter_inappwebview.CookieManager.instance(
        webViewEnvironment: webViewEnvironment,
      ).getCookies(url: webUri, webViewController: controller);
      return cookies.any(
        (c) => c.name == 'cf_clearance' && '${c.value}' != refused,
      );
    } catch (_) {
      return false;
    }
  }

  flutter_inappwebview.HeadlessInAppWebView? headlessWebView;
  headlessWebView = flutter_inappwebview.HeadlessInAppWebView(
    webViewEnvironment: webViewEnvironment,
    initialUrlRequest: flutter_inappwebview.URLRequest(url: webUri),
    onWebContentProcessDidTerminate: (_) => gone = true,
    onRenderProcessGone: (_, _) => gone = true,
    onLoadStop: (controller, loaded) async {
      final ua =
          '${await controller.evaluateJavascript(source: "navigator.userAgent") ?? ''}';
      var found =
          await hasClearanceCookie(controller) ||
          !await siteStillAsks(
            url,
            headers: await _asWebView(webUri, ua, controller),
          );

      await Future.doWhile(() async {
        if (!timeOut && !found) {
          found = await hasClearanceCookie(controller);
        }
        if (!found) {
          await Future.delayed(const Duration(milliseconds: 300));
        }
        return !found && !timeOut && !solved;
      });

      if (found && !solved) {
        await SiteCookies.keep(loaded.toString(), ua, controller);
        // Set after saving, the retry reads the cookies
        solved = true;
      }
    },
  );

  unawaited(headlessWebView.run());

  await Future.doWhile(() async {
    timeOut = gone || time == 15;
    if (solved || timeOut) {
      return false;
    }
    await Future.delayed(const Duration(seconds: 1));
    time++;
    return true;
  });
  try {
    unawaited(headlessWebView.dispose());
  } catch (_) {}
  return solved;
}

Future<Map<String, String>> _asWebView(
  flutter_inappwebview.WebUri url,
  String userAgent,
  flutter_inappwebview.InAppWebViewController controller,
) async {
  final cookies = await flutter_inappwebview.CookieManager.instance(
    webViewEnvironment: webViewEnvironment,
  ).getCookies(url: url, webViewController: controller);
  return {
    HttpHeaders.userAgentHeader: unquoteJsString(userAgent),
    if (cookies.isNotEmpty)
      HttpHeaders.cookieHeader: [
        for (final cookie in cookies) '${cookie.name}=${cookie.value}',
      ].join('; '),
  };
}

Future<void> _evaluateJavascriptViaWebview(HttpRequest request) async {
  try {
    final body = await utf8.decoder.bind(request).join();
    final data = jsonDecode(body) as Map<String, dynamic>;
    final url = data['url'] as String;
    final headers =
        (data['headers'] as Map<String, dynamic>?)?.map(
          (key, value) => MapEntry(key, value.toString()),
        ) ??
        {};
    final scripts =
        (data['scripts'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    final time = ((data['time'] as num?)?.toInt() ?? 30).clamp(1, 120);

    int t = 0;
    bool gone = false;
    bool timeOut = false;
    bool isOk = false;
    String response = "";
    flutter_inappwebview.HeadlessInAppWebView? headlessWebView;
    try {
      headlessWebView = flutter_inappwebview.HeadlessInAppWebView(
        webViewEnvironment: webViewEnvironment,
        onWebViewCreated: (controller) {
          controller.addJavaScriptHandler(
            handlerName: 'setResponse',
            callback: (args) {
              response = args[0] as String;
              isOk = true;
            },
          );
        },
        initialUrlRequest: flutter_inappwebview.URLRequest(
          url: flutter_inappwebview.WebUri(url),
          headers: headers,
        ),
        onWebContentProcessDidTerminate: (_) => gone = true,
        onRenderProcessGone: (_, _) => gone = true,
        onLoadStop: (controller, url) async {
          for (var script in scripts) {
            await controller.platform.evaluateJavascript(source: script);
          }
        },
      );

      await headlessWebView.run();

      await Future.doWhile(() async {
        timeOut = gone || t >= time;
        if (timeOut || isOk) {
          return false;
        }
        await Future.delayed(const Duration(seconds: 1));
        t++;
        return true;
      });
    } finally {
      try {
        await headlessWebView?.dispose();
      } catch (_) {}
    }
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode({'result': response}));
    unawaited(request.response.close());
  } catch (_) {
    request.response
      ..statusCode = HttpStatus.badRequest
      ..write(jsonEncode({'error': 'Invalid JSON'}));
    unawaited(request.response.close());
  }
}
