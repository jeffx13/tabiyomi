import 'package:mangayomi/src/rust/api/rhttp/client.dart' as rust;

class ClientSettings {
  const ClientSettings({
    this.timeout,
    this.connectTimeout,
    this.noProxy = false,
    this.verifyCertificates = true,
    this.dns,
  });

  final Duration? timeout;
  final Duration? connectTimeout;

  final bool noProxy;

  final bool verifyCertificates;
  final DnsSettings? dns;

  ClientSettings withDns(DnsSettings dns) => ClientSettings(
    timeout: timeout,
    connectTimeout: connectTimeout,
    noProxy: noProxy,
    verifyCertificates: verifyCertificates,
    dns: dns,
  );

  rust.ClientSettings native({required int maxRedirects}) =>
      rust.ClientSettings(
        timeout: timeout,
        connectTimeout: connectTimeout,
        noProxy: noProxy,
        maxRedirects: maxRedirects,
        verifyCertificates: verifyCertificates,
        dns: switch (dns) {
          null => null,
          StaticDnsSettings(:final addresses) => rust.dnsOfAddresses(
            addresses: addresses,
          ),
          DynamicDnsSettings(:final resolver) => rust.dnsOfResolver(
            resolver: resolver,
          ),
        },
      );
}

sealed class DnsSettings {
  const DnsSettings();
}

class StaticDnsSettings extends DnsSettings {
  const StaticDnsSettings(this.addresses);

  final Map<String, List<String>> addresses;
}

class DynamicDnsSettings extends DnsSettings {
  const DynamicDnsSettings(this.resolver);

  final Future<List<String>> Function(String host) resolver;
}
