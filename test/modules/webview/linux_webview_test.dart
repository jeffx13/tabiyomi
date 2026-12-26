import 'dart:async';

import 'package:desktop_webview_window/desktop_webview_window.dart';
// ignore: implementation_imports
import 'package:desktop_webview_window/src/native_transport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/webview/linux_webview.dart';
import 'package:material_ui/material_ui.dart';

class _Plugin extends NativeTransport {
  _Plugin() : super.testing();

  final calls = <String>[];
  final made = Completer<Map<Object?, Object?>>();

  @override
  Future<T?> invoke<T>(String method, [Object? arguments]) async {
    calls.add(method);
    return method == 'create' ? await made.future as T : null;
  }
}

WebviewCookie _cookie(String name, String domain) => WebviewCookie(
  name: name,
  value: '1',
  domain: domain,
  path: '/',
  expires: null,
  secure: false,
  httpOnly: false,
  sessionOnly: false,
);

void main() {
  test('a page left while its window is made closes the window', () async {
    final plugin = _Plugin();
    NativeTransport.debugOverride = plugin;
    addTearDown(() => NativeTransport.debugOverride = null);
    final view = LinuxWebView(
      onNavigation: (_) {},
      onUrl: (_) {},
      onClosed: () {},
      onGiven: (_) {},
    );

    final opening = view.open(
      'https://site.example/',
      title: '',
      size: const Size(800, 600),
    );
    view.close();
    plugin.made.complete({'id': 1});
    await opening;

    expect(plugin.calls, ['create', 'close']);
  });

  test("only the page's own cookies are kept from the window's", () {
    final cookies = [
      _cookie('parent', '.site.example'),
      _cookie('own', 'www.site.example'),
      _cookie('sibling', 'cdn.site.example'),
      _cookie('lookalike', 'evilsite.example'),
      _cookie('elsewhere', '.accounts.example'),
    ];

    expect(cookiesForHost(cookies, 'www.site.example'), 'parent=1;own=1');
  });
}
