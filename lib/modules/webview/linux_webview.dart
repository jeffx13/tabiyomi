import 'dart:async';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:mangayomi/eval/lnreader/preferences.dart';
import 'package:mangayomi/services/http/site_cookies.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/web_view.dart';
import 'package:material_ui/material_ui.dart';

/// The window has every site's cookies, send only this host's
@visibleForTesting
String cookiesForHost(List<WebviewCookie> cookies, String host) => [
  for (final cookie in cookies)
    if (cookie.domain.replaceFirst(RegExp(r'^\.'), '') case final domain
        when host == domain || host.endsWith('.$domain'))
      '${cookie.name}=${cookie.value}',
].join(';');

class LinuxWebView {
  LinuxWebView({
    required this.onNavigation,
    required this.onUrl,
    required this.onClosed,
    required this.onGiven,
  });

  final void Function(WebviewNavigationState state) onNavigation;
  final void Function(String url) onUrl;

  final VoidCallback onClosed;

  final void Function(String value) onGiven;

  Webview? _window;
  Timer? _cookieTimer;
  bool _closed = false;

  Future<void> open(
    String url, {
    required String title,
    required Size size,
    String? script,
  }) async {
    final window = await WebviewWindow.create(
      configuration: CreateConfiguration(
        title: title,
        brightness: Brightness.dark,
        titleBar: const TitleBarOptions(
          showNavigation: false,
          showReload: false,
        ),
        windowWidth: (size.width - 64).round(),
        windowHeight: (size.height - 180).round(),
      ),
    );
    // The page may close while the window is being made
    if (_closed) return window.close();
    _window = window;
    final navigation = window.navigationState;
    navigation.addListener(() => onNavigation(navigation.value));
    if (script != null) {
      await window.addScriptToExecuteOnDocumentCreated(script);
    }
    _cookieTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      await _takeCookies();
      if (script != null) await _takeGiven();
    });
    unawaited(window.launch(url));
    unawaited(
      window.onClose.whenComplete(() {
        _closed = true;
        _cookieTimer?.cancel();
        onClosed();
      }),
    );
  }

  Future<void> _takeGiven() async {
    if (_closed) return;
    final said = await _window!.evaluateJavaScript("window.given ?? ''");
    final given = unquoteJsString(said as String? ?? '');
    if (given.isNotEmpty && !_closed) onGiven(given);
  }

  Future<void> _takeCookies() async {
    try {
      // The plugin's URL events include iframes. Linux returns quoted JSON
      final url = unquoteJsString(
        await _window!.evaluateJavaScript("location.href") as String? ?? '',
      );
      if (url.isEmpty || url == 'about:blank') return;
      final cookieList = await _window!.getAllCookies();
      final ua =
          (await _window!.evaluateJavaScript("navigator.userAgent"))
              as String? ??
          "";
      await SiteCookies.keep(
        url,
        ua,
        null,
        cookie: cookiesForHost(cookieList, Uri.parse(url).host),
      );
      await LnReaderPreferences.keepWebStorage(
        url,
        (script) => _window!.evaluateJavaScript(script),
      );
      onUrl(url);
    } catch (e, stackTrace) {
      recordError(e, stack: stackTrace, source: 'webview cookie poll');
    }
  }

  void reload() => _window?.reload();
  void back() => _window?.back();
  void forward() => _window?.forward();

  /// A second close crashes GTK (SIGSEGV)
  void close() {
    _cookieTimer?.cancel();
    if (_closed) return;
    _closed = true;
    _window?.close();
  }
}
