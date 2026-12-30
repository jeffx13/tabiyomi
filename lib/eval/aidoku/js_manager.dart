import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:mangayomi/eval/aidoku/log.dart';
import 'package:mangayomi/eval/js_runtime.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/host_js.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/host_net.dart';
import 'package:mangayomi/utils/web_view.dart';

class AidokuJsManager {
  AidokuJsManager({this.cookieHosts});

  final Iterable<String> Function()? cookieHosts;

  final Map<int, JavascriptRuntime> _contexts = {};
  final Map<int, _Page> _pages = {};

  Future<AidokuJsResponse> answer(AidokuJsRequest request) async {
    try {
      return await _do(request.id, request.action);
    } catch (e, st) {
      AidokuLog.error('Scripts', '${request.action.runtimeType}', e, st);
      return AidokuJsResponse(cookies: const [], error: e.toString());
    }
  }

  Future<AidokuJsResponse> _do(int id, AidokuJsAction action) async {
    var result = const AidokuJsResponse(cookies: []);
    switch (action) {
      case AidokuJsAction_CreateContext():
        _contexts[id] = newJsRuntime();
      case AidokuJsAction_Evaluate(field0: final script):
        result = _resultOf(_context(id).evaluate(script));
      case AidokuJsAction_EvaluateAsync(field0: final script):
        result = _resultOf(
          await callSource(
            _context(id),
            script,
            quiet: const Duration(minutes: 1),
            check: (_) {},
          ),
        );
      case AidokuJsAction_GetProperty(field0: final name):
        result = _resultOf(
          _context(id).evaluate('globalThis[${jsonEncode(name)}]'),
        );
      case AidokuJsAction_DestroyContext():
        _contexts.remove(id)?.dispose();
      case AidokuJsAction_CreateWebView():
        _pages[id] = await _Page.open();
      case AidokuJsAction_SetRuleList(field0: final rules):
        await _page(id).block(rules);
      case AidokuJsAction_Load(field0: final request):
        await _page(id).load(request);
      case AidokuJsAction_LoadHtml(:final html, :final baseUrl):
        await _page(id).loadHtml(html, baseUrl);
      case AidokuJsAction_WaitForLoad():
        await _page(id).waitForLoad();
      case AidokuJsAction_EvaluateInPage(field0: final script):
        result = AidokuJsResponse(
          result: _textOf(
            await _page(id)
                .answer((page) => page.evaluateJavascript(source: script)),
          ),
          cookies: const [],
        );
      case AidokuJsAction_EvaluateAsyncInPage(field0: final script):
        final answer = await _page(id).answer(
          (page) =>
              page.callAsyncJavaScript(functionBody: 'return await ($script);'),
        );
        result = AidokuJsResponse(
          result: _textOf(answer?.value),
          cookies: const [],
          error: answer?.error,
        );
      case AidokuJsAction_AddUserScript(
        :final source,
        :final atDocumentEnd,
        :final forMainFrameOnly,
      ):
        await _page(id).controller.addUserScript(
          userScript: UserScript(
            source: source,
            injectionTime: atDocumentEnd
                ? UserScriptInjectionTime.AT_DOCUMENT_END
                : UserScriptInjectionTime.AT_DOCUMENT_START,
            forMainFrameOnly: forMainFrameOnly,
          ),
        );
      case AidokuJsAction_GetCookies():
        final url = await _ownAddress(id);
        result = AidokuJsResponse(
          cookies: [
            if (url != null)
              for (final cookie in await _cookies.getCookies(url: url))
                AidokuCookie(
                  name: cookie.name,
                  value: '${cookie.value}',
                  expires: switch (cookie.expiresDate) {
                    final date? => date ~/ 1000,
                    null => null,
                  },
                  domain: cookie.domain ?? url.host,
                  path: cookie.path ?? '/',
                  secure: cookie.isSecure ?? false,
                  httpOnly: cookie.isHttpOnly ?? false,
                ),
          ],
        );
      case AidokuJsAction_DeleteCookie(
        :final name,
        :final value,
        :final domain,
      ):
        final url = await _ownAddress(id);
        final cookies = url == null
            ? const <Cookie>[]
            : await _cookies.getCookies(url: url);
        final cookie = cookies.firstWhere(
          (cookie) =>
              cookie.name == name &&
              (value == null || '${cookie.value}' == value) &&
              (domain == null || (cookie.domain ?? url!.host) == domain),
        );
        await _cookies.deleteCookie(
          url: url!,
          name: name,
          domain: cookie.domain,
          path: cookie.path ?? '/',
        );
      case AidokuJsAction_DeleteAllCookies():
        if (await _ownAddress(id) case final url?) {
          await _cookies.deleteCookies(url: url);
        }
      case AidokuJsAction_DestroyWebView():
        await _pages.remove(id)?.close();
    }
    return result;
  }

  JavascriptRuntime _context(int id) =>
      _contexts[id] ?? (throw StateError('no context $id'));

  _Page _page(int id) => _pages[id] ?? (throw StateError('no web view $id'));

  AidokuJsResponse _resultOf(JsEvalResult result) => result.isError
      ? AidokuJsResponse(cookies: const [], error: result.stringResult)
      : AidokuJsResponse(cookies: const [], result: result.stringResult);

  static String? _textOf(Object? value) => switch (value) {
    null => null,
    bool() => value ? '1' : '0',
    double() when value == value.truncateToDouble() && value.isFinite =>
      value.toInt().toString(),
    _ => value.toString(),
  };

  static CookieManager get _cookies =>
      CookieManager.instance(webViewEnvironment: webViewEnvironment);

  /// Only give out the URL while the source may see its cookies
  Future<WebUri?> _ownAddress(int id) async {
    final url = await _page(id).controller.getUrl();
    final host = url?.host.toLowerCase() ?? '';
    if (host.isEmpty) return null;
    final own =
        cookieHosts?.call().any((h) => host == h || host.endsWith('.$h')) ??
        true;
    return own ? url : null;
  }

  void dispose() {
    for (final context in _contexts.values) {
      context.dispose();
    }
    _contexts.clear();
    for (final page in _pages.values) {
      unawaited(page.close().catchError((_) {}));
    }
    _pages.clear();
  }
}

class _Page {
  _Page(this._view, this.controller);

  static Future<_Page> open() async {
    if (!hasWebView) throw StateError('no web view on this device');
    final created = Completer<InAppWebViewController>();
    late final _Page page;
    final view = HeadlessInAppWebView(
      webViewEnvironment: webViewEnvironment,
      // Zero like Aidoku, source scripts check it to tell nothing scrolls
      initialSize: Size.zero,
      onWebViewCreated: created.complete,
      onLoadStop: (_, _) => page._finish(),
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame != false &&
            error.type != WebResourceErrorType.CANCELLED) {
          page._finish();
        }
      },
      onWebContentProcessDidTerminate: (_) => page._end(),
      onRenderProcessGone: (_, _) => page._end(),
    );
    await view.run();
    return page = _Page(
      view,
      await created.future.timeout(const Duration(seconds: 20)),
    );
  }

  final HeadlessInAppWebView _view;
  final InAppWebViewController controller;

  var _loaded = Completer<void>();

  void _finish() {
    if (!_loaded.isCompleted) _loaded.complete();
  }

  var _ended = Completer<void>();

  void _end() {
    _ended.complete();
    _ended = Completer();
    _finish();
  }

  /// A page whose process ended never answers
  Future<T> answer<T>(Future<T> Function(InAppWebViewController page) ask) =>
      Future.any([
        ask(controller),
        _ended.future.then((_) => throw StateError('the page has ended')),
      ]);

  Future<void> block(String rules) => controller.setSettings(
    settings: InAppWebViewSettings(
      contentBlockers: [
        for (final rule in jsonDecode(rules) as List)
          ContentBlocker.fromMap({
            for (final MapEntry(:key, :value) in (rule as Map).entries)
              key: value as Map,
          }),
      ],
    ),
  );

  Future<void> load(AidokuNetRequest request) {
    _loaded = Completer();
    return controller.loadUrl(
      urlRequest: URLRequest(
        url: WebUri(request.url),
        method: request.method,
        headers: {for (final (name, value) in request.headers) name: value},
        body: request.body,
      ),
    );
  }

  Future<void> loadHtml(String html, String? baseUrl) {
    _loaded = Completer();
    return controller.loadData(
      data: html,
      baseUrl: baseUrl == null ? null : WebUri(baseUrl),
    );
  }

  Future<void> waitForLoad() async {
    await _loaded.future.timeout(const Duration(seconds: 30), onTimeout: () {});
    _loaded = Completer();
  }

  Future<void> close() => _view.dispose();
}
