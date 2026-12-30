import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/aidoku/drawing.dart';
import 'package:mangayomi/eval/aidoku/js_manager.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/host_canvas.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/host_js.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/host_net.dart';
import 'package:mangayomi/utils/platform_utils.dart';

class _Platform extends InAppWebViewPlatform {
  late _View view;
  final cookies = _Cookies();

  @override
  PlatformHeadlessInAppWebView createPlatformHeadlessInAppWebView(
    PlatformHeadlessInAppWebViewCreationParams params,
  ) => view = _View(params);

  @override
  PlatformCookieManager createPlatformCookieManager(
    PlatformCookieManagerCreationParams params,
  ) => cookies;
}

class _View extends PlatformHeadlessInAppWebView {
  _View(super.params) : super.implementation();

  final page = _Page();
  var gone = false;

  late final Object _controller =
      params.controllerFromPlatform!(page) as Object;

  @override
  Future<void> run() async => params.onWebViewCreated!(_controller);

  void loaded() => params.onLoadStop!(_controller, page.at);

  void end() => params.onWebContentProcessDidTerminate!(_controller);

  @override
  Future<void> dispose() async => gone = true;
}

class _Page extends PlatformInAppWebViewController {
  _Page()
    : super.implementation(
        const PlatformInAppWebViewControllerCreationParams(id: 0),
      );

  final told = <String>[];
  WebUri? at;
  Object? result;
  var silent = false;

  @override
  Future<WebUri?> getUrl() async => at;

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    @Deprecated('') Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async {
    at = urlRequest.url;
    told.add(
      '${urlRequest.method} $at ${urlRequest.headers} '
      '${utf8.decode(urlRequest.body ?? [])}',
    );
  }

  @override
  Future<void> addUserScript({required UserScript userScript}) async =>
      told.add(
        '${userScript.source} at ${userScript.injectionTime} '
        '${userScript.forMainFrameOnly}',
      );

  @override
  Future<dynamic> evaluateJavascript({
    required String source,
    ContentWorld? contentWorld,
  }) => silent ? Completer<Object?>().future : Future.value(result);
}

class _Cookies extends PlatformCookieManager {
  _Cookies()
    : super.implementation(const PlatformCookieManagerCreationParams());

  final kept = [
    Cookie(name: 'cf', value: '1', domain: '.own.test', expiresDate: 7000),
    Cookie(name: 'cf', value: '2', domain: 'own.test'),
  ];

  @override
  Future<List<Cookie>> getCookies({
    required WebUri url,
    @Deprecated('') PlatformInAppWebViewController? iosBelow11WebViewController,
    PlatformInAppWebViewController? webViewController,
  }) async => kept;

  @override
  Future<bool> deleteCookie({
    required WebUri url,
    required String name,
    String path = '/',
    String? domain,
    @Deprecated('') PlatformInAppWebViewController? iosBelow11WebViewController,
    PlatformInAppWebViewController? webViewController,
  }) async {
    kept.removeWhere((c) => c.name == name && c.domain == domain);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a web view', () {
    final platform = _Platform();
    late AidokuJsManager scripts;

    setUpAll(() => InAppWebViewPlatform.instance = platform);
    setUp(() async {
      debugPlatformOverride = TargetPlatform.iOS;
      scripts = AidokuJsManager(cookieHosts: () => ['own.test']);
      await scripts.answer(
        const AidokuJsRequest(id: 1, action: AidokuJsAction.createWebView()),
      );
    });
    tearDown(() {
      scripts.dispose();
      debugPlatformOverride = null;
    });

    Future<AidokuJsResponse> ask(AidokuJsAction action, {int id = 1}) =>
        scripts.answer(AidokuJsRequest(id: id, action: action));

    Future<void> open(String url) => ask(
      AidokuJsAction.load(
        AidokuNetRequest(
          method: 'POST',
          url: url,
          headers: const [('Cache-Control', 'no-cache')],
          body: utf8.encode('q'),
          timeoutMs: 1000,
        ),
      ),
    );

    test('loads as the source asks, its scripts in time', () async {
      await ask(
        const AidokuJsAction.addUserScript(
          source: 'hook()',
          atDocumentEnd: false,
          forMainFrameOnly: true,
        ),
      );
      await open('https://own.test/1');
      expect(platform.view.page.told, [
        'hook() at ${UserScriptInjectionTime.AT_DOCUMENT_START} true',
        'POST https://own.test/1 {Cache-Control: no-cache} q',
      ]);
      expect(platform.view.params.initialSize, Size.zero);

      var over = false;
      final wait = ask(const AidokuJsAction.waitForLoad())
          .then((_) => over = true);
      await pumpEventQueue();
      expect(over, isFalse);
      platform.view.loaded();
      await wait;

      await ask(const AidokuJsAction.destroyWebView());
      expect(platform.view.gone, isTrue);
      expect(
        (await ask(const AidokuJsAction.evaluateInPage('1'))).error,
        isNotNull,
      );
    });

    test('answers with text, and with nothing for nothing', () async {
      Future<String?> given(Object? result) async {
        platform.view.page.result = result;
        final answer = await ask(const AidokuJsAction.evaluateInPage('x'));
        expect(answer.error, isNull);
        return answer.result;
      }

      expect(await given('text'), 'text');
      expect(await given(true), '1');
      expect(await given(3.0), '3');
      expect(await given(2.5), '2.5');
      expect(await given(null), isNull);
    });

    test('one that the system ends leaves nobody waiting', () async {
      await open('https://own.test/1');
      platform.view.page.silent = true;
      final answer = ask(const AidokuJsAction.evaluateInPage('x'));
      final load = ask(const AidokuJsAction.waitForLoad());
      await pumpEventQueue();
      platform.view.end();
      expect((await answer).error, isNotNull);
      expect((await load).error, isNull);

      platform.view.page
        ..silent = false
        ..result = 'text';
      await open('https://own.test/2');
      final next = await ask(const AidokuJsAction.evaluateInPage('x'));
      expect((next.result, next.error), ('text', null));
    }, timeout: const Timeout(Duration(seconds: 10)));

    test("tells and forgets only its own site's cookies", () async {
      await open('https://other.test/');
      expect((await ask(const AidokuJsAction.getCookies())).cookies, isEmpty);
      await open('https://www.own.test/');
      final [first, _] = (await ask(const AidokuJsAction.getCookies())).cookies;
      expect((first.name, first.domain, first.expires), ('cf', '.own.test', 7));
      await ask(const AidokuJsAction.deleteCookie(name: 'cf', value: '2'));
      expect(platform.cookies.kept.single.value, '1');
      expect(
        (await ask(const AidokuJsAction.deleteCookie(name: 'none'))).error,
        isNotNull,
      );
    });
  });

  test('shapes are drawn where they belong, and text at its size', () async {
    List<AidokuPathStep> box(double x, double y, double size) => [
      AidokuPathStep.moveTo(x, y),
      AidokuPathStep.lineTo(x + size, y),
      AidokuPathStep.lineTo(x + size, y + size),
      AidokuPathStep.lineTo(x, y + size),
      const AidokuPathStep.close(),
    ];
    final unmoved = Float64List.fromList([1, 0, 0, 1, 0, 0]);
    final pixels = await drawForAidoku(
      AidokuDrawing(
        width: 40,
        height: 40,
        marks: [
          AidokuMark(
            transform: Float64List.fromList([2, 0, 0, 2, 10, 0]),
            color: 0xffff0000,
            shape: AidokuShape.fill(path: box(0, 0, 5)),
          ),
          AidokuMark(
            transform: unmoved,
            color: 0x8000ff00,
            shape: AidokuShape.stroke(
              path: const [
                AidokuPathStep.moveTo(0, 30),
                AidokuPathStep.lineTo(40, 30),
              ],
              width: 4,
              cap: 2,
              join: 2,
              miterLimit: 10,
              dashes: Float64List.fromList([10, 10]),
              dashOffset: 0,
            ),
          ),
          AidokuMark(
            transform: unmoved,
            color: 0xff0000ff,
            shape: const AidokuShape.text(
              text: 'X',
              size: 8,
              x: 30,
              y: 10,
              font: AidokuFont(weight: 400),
            ),
          ),
        ],
      ),
    );
    String at(int x, int y) => pixels.skip((y * 40 + x) * 4).take(4).join(' ');
    const nothing = '0 0 0 0';
    expect([at(10, 0), at(19, 9)], everyElement('255 0 0 255'));
    expect([at(9, 0), at(20, 9)], everyElement(nothing));
    expect([at(5, 29), at(5, 31)], everyElement('0 255 0 128'));
    expect([at(15, 30), at(5, 33)], everyElement(nothing));
    expect([at(31, 12), at(37, 17)], everyElement('0 0 255 255'));
    expect([at(29, 12), at(31, 9)], everyElement(nothing));
  });
}
