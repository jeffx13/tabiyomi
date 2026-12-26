class DoHProvider {
  final int id;

  final String name;

  final String url;

  /// Bootstrap IPs avoid a poisoned system DNS
  final List<String> bootstrapIPs;

  final bool http2Only;

  const DoHProvider({
    required this.id,
    required this.name,
    required this.url,
    required this.bootstrapIPs,
    this.http2Only = false,
  });

  @override
  String toString() => name;
}

final class DoHProviders {
  static const int customId = 999;

  static DoHProvider custom(String url) => DoHProvider(
    id: customId,
    name: 'Custom',
    url: url,
    bootstrapIPs: const [],
  );

  static const cloudflare = DoHProvider(
    id: 0,
    name: 'Cloudflare',
    url: 'https://cloudflare-dns.com/dns-query',
    bootstrapIPs: [
      '162.159.36.1',
      '162.159.46.1',
      '1.1.1.1',
      '1.0.0.1',
      '162.159.132.53',
      '2606:4700:4700::1111',
      '2606:4700:4700::1001',
      '2606:4700:4700::0064',
      '2606:4700:4700::6400',
    ],
  );

  static const google = DoHProvider(
    id: 1,
    name: 'Google',
    url: 'https://dns.google/dns-query',
    bootstrapIPs: [
      '8.8.4.4',
      '8.8.8.8',
      '2001:4860:4860::8888',
      '2001:4860:4860::8844',
    ],
  );

  static const adguard = DoHProvider(
    id: 2,
    name: 'AdGuard',
    url: 'https://dns-unfiltered.adguard.com/dns-query',
    bootstrapIPs: [
      '94.140.14.140',
      '94.140.14.141',
      '2a10:50c0::1:ff',
      '2a10:50c0::2:ff',
    ],
  );

  static const quad9 = DoHProvider(
    id: 3,
    name: 'Quad9',
    url: 'https://dns.quad9.net/dns-query',
    bootstrapIPs: ['9.9.9.9', '149.112.112.112', '2620:fe::fe', '2620:fe::9'],
    http2Only: true,
  );

  static const alidns = DoHProvider(
    id: 4,
    name: 'AliDNS',
    url: 'https://dns.alidns.com/dns-query',
    bootstrapIPs: [
      '223.5.5.5',
      '223.6.6.6',
      '2400:3200::1',
      '2400:3200:baba::1',
    ],
  );

  static const dnspod = DoHProvider(
    id: 5,
    name: 'DNSPod',
    url: 'https://doh.pub/dns-query',
    bootstrapIPs: ['1.12.12.12', '120.53.53.53'],
  );

  static const dns360 = DoHProvider(
    id: 6,
    name: '360 DNS',
    url: 'https://doh.360.cn/dns-query',
    bootstrapIPs: [
      '101.226.4.6',
      '218.30.118.6',
      '123.125.81.6',
      '140.207.198.6',
      '180.163.249.75',
      '101.199.113.208',
      '36.99.170.86',
    ],
  );

  static const quad101 = DoHProvider(
    id: 7,
    name: 'Quad101',
    url: 'https://dns.twnic.tw/dns-query',
    bootstrapIPs: ['101.101.101.101', '2001:de4::101', '2001:de4::102'],
  );

  static const mullvad = DoHProvider(
    id: 8,
    name: 'Mullvad',
    url: 'https://dns.mullvad.net/dns-query',
    bootstrapIPs: ['194.242.2.2', '2a07:e340::2'],
    http2Only: true,
  );

  static const controld = DoHProvider(
    id: 9,
    name: 'ControlD',
    url: 'https://freedns.controld.com/p0',
    bootstrapIPs: ['76.76.2.0', '76.76.10.0', '2606:1a40::', '2606:1a40:1::'],
  );

  static const njalla = DoHProvider(
    id: 10,
    name: 'Njalla',
    url: 'https://dns.njal.la/dns-query',
    bootstrapIPs: ['95.215.19.53', '2001:67c:2354:2::53'],
  );

  static const shecan = DoHProvider(
    id: 11,
    name: 'Shecan',
    url: 'https://free.shecan.ir/dns-query',
    bootstrapIPs: ['178.22.122.100', '185.51.200.2'],
  );

  static const List<DoHProvider> all = [
    cloudflare,
    google,
    adguard,
    quad9,
    alidns,
    dnspod,
    dns360,
    quad101,
    mullvad,
    controld,
    njalla,
    shecan,
  ];

  static final Map<int, DoHProvider> byId = {
    for (final provider in all) provider.id: provider,
  };
}
