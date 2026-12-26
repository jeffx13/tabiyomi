import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    as flutter_inappwebview;
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/eval/lnreader/preferences.dart';
import 'package:mangayomi/eval/model/m_source.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/http/cloudflare_challenge.dart';
import 'package:mangayomi/services/http/dart_http_client.dart';
import 'package:mangayomi/services/http/doh/doh_custom_store.dart';
import 'package:mangayomi/services/http/doh/doh_providers.dart';
import 'package:mangayomi/services/http/doh/doh_resolver.dart';
import 'package:mangayomi/services/http/request_headers.dart';
import 'package:mangayomi/services/http/rhttp/rhttp_client.dart';
import 'package:mangayomi/services/http/rhttp/rhttp_settings.dart';
import 'package:mangayomi/services/http/source_answers.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/same_site.dart';

flutter_inappwebview.WebViewEnvironment? webViewEnvironment;

bool get hasWebView => isMobile || isApple || webViewEnvironment != null;

class MClient {
  MClient();
  static const defaultRequestTimeout = Duration(seconds: 60);
  static const defaultConnectTimeout = Duration(seconds: 15);

  static const downloadSettings = ClientSettings(
    connectTimeout: defaultConnectTimeout,
  );

  static final Map<Object, Client> rhttpPool = {};

  @visibleForTesting
  static Client Function(ClientSettings) createRhttpClient = (settings) =>
      RhttpClient(settings);

  @visibleForTesting
  static Client? standIn;

  // One per server, a new closure per call prevents client reuse
  static final Map<String, DnsSettings> _dohDns = {};

  static Duration? _seconds(Object? value) =>
      value is num ? Duration(seconds: value.toInt()) : null;

  static Client httpClient({
    Map<String, dynamic>? reqcopyWith,
    ClientSettings? settings,
    DnsSettings? dnsSettings,
  }) {
    if (standIn case final client?) return client;
    final noProxy = reqcopyWith?["noProxy"] ?? false;
    final timeout = _seconds(reqcopyWith?["timeout"]) ?? defaultRequestTimeout;
    final connectTimeout =
        _seconds(reqcopyWith?["connectTimeout"]) ?? defaultConnectTimeout;
    final verify = reqcopyWith?["verifyCertificates"] ?? true;
    if (!(reqcopyWith?["useDartHttpClient"] ?? false)) {
      try {
        final key = settings == null
            ? (noProxy, timeout, connectTimeout, verify, dnsSettings)
            : (settings, dnsSettings);
        return rhttpPool.putIfAbsent(key, () {
          final built =
              settings ??
              ClientSettings(
                noProxy: noProxy,
                timeout: timeout,
                connectTimeout: connectTimeout,
                verifyCertificates: verify,
              );
          return createRhttpClient(
            dnsSettings == null ? built : built.withDns(dnsSettings),
          );
        });
      } catch (_) {}
    }
    return rhttpPool.putIfAbsent(
      ('dart', noProxy, timeout, connectTimeout, verify, dnsSettings),
      () => createDartHttpClient(
        timeout: timeout,
        connectTimeout: connectTimeout,
        verifyCertificates: verify,
        noProxy: noProxy,
        resolver: dnsSettings is DynamicDnsSettings
            ? dnsSettings.resolver
            : null,
      ),
    );
  }

  static DoHProvider? get dohProvider {
    final appSettings = settingsRepository.currentOrNull;
    final id = appSettings?.doHProviderId;
    if (!(appSettings?.doHEnabled ?? false) || id == null) return null;
    if (id != DoHProviders.customId) return DoHProviders.byId[id];
    final url = DohCustomStore.url.trim();
    return url.isEmpty ? null : DoHProviders.custom(url);
  }

  static DnsSettings? dnsOf(DoHProvider? provider) => provider == null
      ? null
      : _dohDns.putIfAbsent(
          provider.url,
          () => DynamicDnsSettings(
            (host) => DoHResolver.resolve(host, provider: provider),
          ),
        );

  static Client downloadClient(DoHProvider? doh) =>
      httpClient(settings: downloadSettings, dnsSettings: dnsOf(doh));

  static InterceptedClient init({
    MSource? source,
    Map<String, dynamic>? reqcopyWith,
    bool showCloudFlareError = true,
    bool useDefaultUserAgent = false,
  }) {
    return InterceptedClient.build(
      client: httpClient(
        dnsSettings: dnsOf(dohProvider),
        reqcopyWith: reqcopyWith,
      ),
      retryPolicy: ResolveCloudFlareChallenge(showCloudFlareError),
      interceptors: [
        MCookieManager(reqcopyWith, useDefaultUserAgent: useDefaultUserAgent),
        LoggerInterceptor(showCloudFlareError),
      ],
    );
  }

  static bool _hostsMatch(String a, String b) {
    return a == b || a.endsWith('.$b') || b.endsWith('.$a');
  }

  static Iterable<MCookie> _cookiesOf(String url, List<MCookie>? cookiesList) {
    cookiesList ??= settingsRepository.currentOrNull?.cookiesList ?? [];
    if (cookiesList.isEmpty) return const [];
    final host = Uri.parse(url).host;
    return cookiesList.where(
      (element) =>
          element.host != null &&
          element.cookie != null &&
          element.cookie!.isNotEmpty &&
          _hostsMatch(host, element.host!),
    );
  }

  static String? cookieAgent(String url, {List<MCookie>? cookiesList}) =>
      _cookiesOf(
        url,
        cookiesList,
      ).map((cookie) => cookie.userAgent).nonNulls.lastOrNull;

  static Map<String, String> getCookiesPref(
    String url, {
    List<MCookie>? cookiesList,
  }) {
    final matching = _cookiesOf(url, cookiesList);
    if (matching.isEmpty) return {};
    final cookieMap = <String, String>{};
    for (final entry in matching) {
      for (final pair in entry.cookie!.split(';')) {
        final trimmed = pair.trim();
        if (trimmed.isEmpty) continue;
        final parts = trimmed.split('=');
        if (parts.length >= 2) {
          final key = parts[0].trim();
          final val = parts.sublist(1).join('=').trim();
          cookieMap[key] = val;
        }
      }
    }
    if (cookieMap.isEmpty) return {};
    final combined = cookieMap.entries
        .map((e) => '${e.key}=${e.value}')
        .join('; ');
    return {HttpHeaders.cookieHeader: combined};
  }

  static Future<void> setCookie(
    String url,
    String? ua,
    flutter_inappwebview.InAppWebViewController? webViewController, {
    String? cookie,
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
    await settingsRepository.update((s) {
      s.cookiesList = [
        ...removeCookiesForHost(s.cookiesList ?? [], host),
        MCookie(
          host: host,
          cookie: newCookie,
          userAgent: normalizedUa.isEmpty ? null : normalizedUa,
        ),
      ];
    });
  }

  static List<MCookie> removeCookiesForHost(
    List<MCookie> allCookies,
    String host,
  ) {
    return allCookies
        .where((c) => c.host != null && !_hostsMatch(host, c.host!))
        .toList();
  }

  static Future<void> deleteAllCookies(String url) async {
    final oldCookies = settingsRepository.current.cookiesList ?? [];
    final host = Uri.parse(url).host;
    final newCookies = removeCookiesForHost(oldCookies, host);
    await settingsRepository.update((s) => s.cookiesList = newCookies);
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
    await deleteAllCookies(url!);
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
