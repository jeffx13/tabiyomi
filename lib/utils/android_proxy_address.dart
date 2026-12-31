String normalizeAndroidProxyAddress(String raw) {
  var address = raw.trim();
  while (address.endsWith('/')) {
    address = address.substring(0, address.length - 1);
  }
  if (address.isEmpty) return '';
  if (!address.startsWith('http')) address = 'http://$address';
  final uri = Uri.tryParse(address);
  if (uri != null &&
      !_port.hasMatch(address) &&
      (uri.host == 'localhost' || _ipv4.hasMatch(uri.host))) {
    return uri.replace(port: 8080).toString();
  }
  return address;
}

bool isLocalAndroidProxy(String? address) {
  final normalized = normalizeAndroidProxyAddress(address ?? '');
  return normalized.isEmpty ||
      const {
        '127.0.0.1',
        'localhost',
        '::1',
      }.contains(Uri.tryParse(normalized)?.host);
}

bool isValidAndroidProxyAddress(String raw) {
  final address = normalizeAndroidProxyAddress(raw);
  return address.isEmpty || (Uri.tryParse(address)?.host.isNotEmpty ?? false);
}

// Uri drops a typed :80 or :443
final _port = RegExp(r'^https?://[^/?#]*:\d+(?=[/?#]|$)');

final _ipv4 = RegExp(
  r'^((25[0-5]|(2[0-4]|1[0-9]|[1-9]|)[0-9])(\.(?!$)|$)){4}$',
);
