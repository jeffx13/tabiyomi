import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show Client;
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/http/dart_http_client.dart';
import 'package:mangayomi/services/http/doh/doh_custom_store.dart';
import 'package:mangayomi/services/http/doh/doh_providers.dart';
import 'package:mangayomi/services/http/doh/doh_resolver.dart';
import 'package:mangayomi/services/http/rhttp/rhttp_client.dart';
import 'package:mangayomi/services/http/rhttp/rhttp_settings.dart';
import 'package:mangayomi/services/http/source_client.dart';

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

  static SourceClient init({
    Map<String, dynamic>? reqcopyWith,
    bool showCloudFlareError = true,
    bool useDefaultUserAgent = false,
  }) => SourceClient(
    httpClient(dnsSettings: dnsOf(dohProvider), reqcopyWith: reqcopyWith),
    options: reqcopyWith,
    passesChecks: showCloudFlareError,
    useDefaultUserAgent: useDefaultUserAgent,
  );
}
