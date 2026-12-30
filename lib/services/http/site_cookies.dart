import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    as flutter_inappwebview;
import 'package:mangayomi/eval/lnreader/preferences.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/same_site.dart';
import 'package:mangayomi/utils/web_view.dart';

abstract final class SiteCookies {
  // Match both ways, or www. cookies miss the bare domain
  static bool _hostsMatch(String a, String b) {
    return a == b || a.endsWith('.$b') || b.endsWith('.$a');
  }

  static Iterable<MCookie> _of(String url, List<MCookie>? all) {
    final host = Uri.parse(url).host;
    return (all ?? settingsRepository.currentOrNull?.cookiesList ?? const [])
        .where(
          (kept) =>
              kept.host != null &&
              (kept.cookie?.isNotEmpty ?? false) &&
              _hostsMatch(host, kept.host!),
        );
  }

  static Map<String, String> _named(Iterable<String> cookies) => {
    for (final cookie in cookies)
      for (final pair in cookie.split(';'))
        if (pair.indexOf('=') case final at when at >= 0)
          pair.substring(0, at).trim(): pair.substring(at + 1).trim(),
  };

  static String _joined(Map<String, String> named) =>
      named.entries.map((e) => '${e.key}=${e.value}').join('; ');

  static String? agent(String url, [List<MCookie>? all]) =>
      _of(url, all).map((kept) => kept.userAgent).nonNulls.lastOrNull;

  static Map<String, String> header(String url, [List<MCookie>? all]) {
    final named = _named(_of(url, all).map((kept) => kept.cookie!));
    return named.isEmpty ? {} : {HttpHeaders.cookieHeader: _joined(named)};
  }

  static Future<void> keep(
    String url,
    String? ua,
    flutter_inappwebview.InAppWebViewController? webViewController, {
    String? cookie,
    bool beside = false,
  }) async {
    List<String> cookies = [];
    if (cookie != null && cookie.isNotEmpty) {
      cookies = cookie
          .split(RegExp('(?<=)(,)(?=[^;]+?=)'))
          .where((cookie) => cookie.isNotEmpty)
          .toList();
    } else if (!Platform.isLinux) {
      cookies =
          (await flutter_inappwebview.CookieManager.instance(
                webViewEnvironment: webViewEnvironment,
              ).getCookies(
                url: flutter_inappwebview.WebUri(url),
                webViewController: webViewController,
              ))
              .map((e) => "${e.name}=${e.value}")
              .toList();
    }
    final normalizedUa = unquoteJsString(ua ?? '');
    if (cookies.isEmpty) return;
    final host = Uri.parse(url).host;
    final newCookie = cookies.join("; ");
    // Merge inside update(), or overlapping calls overwrite each other
    await settingsRepository.update((s) {
      final all = s.cookiesList ?? const <MCookie>[];
      s.cookiesList = [
        ...without(host, all),
        MCookie(
          host: host,
          cookie: beside
              ? _joined(
                  _named([
                    ..._of(url, all).map((kept) => kept.cookie!),
                    newCookie,
                  ]),
                )
              : newCookie,
          userAgent: normalizedUa.isEmpty ? null : normalizedUa,
        ),
      ];
    });
  }

  static List<MCookie> without(String host, List<MCookie> all) => [
    for (final kept in all)
      if (kept.host != null && !_hostsMatch(host, kept.host!)) kept,
  ];

  static Future<void> forget(String url) async {
    final host = Uri.parse(url).host;
    await settingsRepository.update(
      (s) => s.cookiesList = without(host, s.cookiesList ?? const []),
    );
    await LnReaderPreferences.forgetWebStorage(
      (site) => _hostsMatch(host, site),
    );
    if (!hasWebView) return;
    try {
      await flutter_inappwebview.CookieManager.instance(
        webViewEnvironment: webViewEnvironment,
      ).deleteCookies(url: flutter_inappwebview.WebUri(url));
      await _forgetPageStorage(host);
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'web view');
    }
  }

  static Future<void> signOutUnlessShared(
    String? url,
    Iterable<String?> others,
  ) async {
    String hostOf(String? url) => Uri.tryParse(url ?? '')?.host ?? '';
    final host = hostOf(url);
    if (host.isEmpty || others.any((o) => sameSite(host, hostOf(o)))) return;
    await forget(url!);
  }

  static Future<void> _forgetPageStorage(String host) async {
    if (isAndroid) {
      final storage = flutter_inappwebview.WebStorageManager.instance();
      for (final kept in await storage.getOrigins()) {
        final origin = kept.origin ?? '';
        final site = Uri.tryParse(origin)?.host ?? '';
        if (site.isNotEmpty && _hostsMatch(host, site)) {
          await storage.deleteOrigin(origin: origin);
        }
      }
    } else if (isApple) {
      final types = {
        flutter_inappwebview.WebsiteDataType.WKWebsiteDataTypeLocalStorage,
        flutter_inappwebview.WebsiteDataType.WKWebsiteDataTypeSessionStorage,
        flutter_inappwebview
            .WebsiteDataType
            .WKWebsiteDataTypeIndexedDBDatabases,
      };
      final storage = flutter_inappwebview.WebStorageManager.instance();
      await storage.removeDataFor(
        dataTypes: types,
        dataRecords: [
          for (final record in await storage.fetchDataRecords(dataTypes: types))
            if (_hostsMatch(host, record.displayName ?? '-')) record,
        ],
      );
    }
  }
}
