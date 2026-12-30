import 'dart:collection';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:mangayomi/eval/lnreader/preferences.dart';
import 'package:mangayomi/services/http/site_cookies.dart';
import 'package:mangayomi/utils/web_view.dart';
import 'package:url_launcher/url_launcher.dart';

class MyInAppBrowser extends InAppBrowser {
  void Function(InAppWebViewController) controller;
  void Function(int) onProgress;
  void Function() onExitCallback;

  void Function() onLoaded;
  MyInAppBrowser({
    required this.controller,
    required this.onProgress,
    required this.onExitCallback,
    required this.onLoaded,
    UnmodifiableListView<UserScript>? scripts,
  }) : super(
         webViewEnvironment: webViewEnvironment,
         initialUserScripts: scripts,
       );

  @override
  Future onBrowserCreated() async {
    controller.call(webViewController!);
  }

  @override
  void onProgressChanged(progress) {
    onProgress.call(progress);
  }

  @override
  void onExit() {
    onExitCallback.call();
  }

  @override
  void onLoadStop(url) async {
    if (webViewController case final controller?) {
      await keepSignIn(controller, url.toString());
      onLoaded.call();
    }
  }

  @override
  Future<NavigationActionPolicy> shouldOverrideUrlLoading(navigationAction) =>
      navigationPolicy(navigationAction);
}

Future<void> keepSignIn(InAppWebViewController controller, String url) async {
  Future<Object?> evaluate(String script) =>
      controller.evaluateJavascript(source: script);
  final ua = await evaluate('navigator.userAgent');
  await SiteCookies.keep(url, '${ua ?? ''}', controller);
  await LnReaderPreferences.keepWebStorage(url, evaluate);
}

Future<NavigationActionPolicy> navigationPolicy(
  NavigationAction navigationAction,
) async {
  final uri = navigationAction.request.url;
  if (uri == null ||
      const [
        "http",
        "https",
        "file",
        "chrome",
        "data",
        "javascript",
        "about",
      ].contains(uri.scheme)) {
    return NavigationActionPolicy.ALLOW;
  }
  // Apple web views report no gesture, only link activation
  final tapped =
      navigationAction.hasGesture == true ||
      navigationAction.navigationType == NavigationType.LINK_ACTIVATED;
  if (!tapped) return NavigationActionPolicy.CANCEL;
  return await _launchExternal(uri)
      ? NavigationActionPolicy.CANCEL
      : NavigationActionPolicy.ALLOW;
}

// canLaunchUrl only sees apps in the Android manifest's queries
Future<bool> _launchExternal(Uri uri) async {
  try {
    return await launchUrl(uri);
  } catch (_) {
    return false;
  }
}
