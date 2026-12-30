import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/webview/webview.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_app.dart';
import '../../support/test_db.dart';

class _Platform extends InAppWebViewPlatform {
  _View? view;

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) => view = _View(params, view?.page ?? _Page());
}

class _View extends PlatformInAppWebViewWidget {
  _View(super.params, this.page) : super.implementation();

  final _Page page;
  late final _controller = params.controllerFromPlatform!(page) as Object;

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  Widget build(BuildContext context) {
    if (!page.begun) params.onWebViewCreated!(_controller);
    page.begun = true;
    return const SizedBox.expand();
  }

  @override
  void dispose() {}

  void come() => params.onPageCommitVisible!(_controller, null);

  void end() => params.onWebContentProcessDidTerminate!(_controller);
}

class _Page extends PlatformInAppWebViewController {
  _Page()
    : super.implementation(
        const PlatformInAppWebViewControllerCreationParams(id: 0),
      );

  var begun = false;
  final told = <String>[];

  @override
  Future<void> reload() async => told.add('reload');

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    @Deprecated('') Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async => told.add('${urlRequest.url}');

  @override
  void dispose({bool isKeepAlive = false}) {}
}

void main() {
  setUpAll(openTestDb);

  testWidgets('a page that the system ended comes back, and is given up when '
      'it goes on ending', (tester) async {
    debugPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugPlatformOverride = null);
    final platform = _Platform();
    InAppWebViewPlatform.instance = platform;
    const url = 'https://site.example/login';
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          const MangaWebView(url: url, title: ''),
          theme: testTheme(brightness: Brightness.dark),
        ),
      ),
    );
    await tester.pump();
    final told = platform.view!.page.told;

    platform.view!.end();
    expect(told, [url]);
    platform.view!
      ..come()
      ..end();
    expect(told, [url, 'reload']);
    await tester.pump();
    expect(find.text('Retry'), findsNothing);

    platform.view!.end();
    await tester.pump();
    expect(told, hasLength(2));
    await tester.tap(find.text('Retry'));
    expect(told.last, url);
  });
}
