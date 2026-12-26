import 'dart:io';

bool sameSite(String a, String b) => a.isNotEmpty && _siteOf(a) == _siteOf(b);

const _shared = {'github.io', 'blogspot.com', 'pages.dev', 'workers.dev'};

const _generic = {'ac', 'co', 'com', 'edu', 'gov', 'net', 'ne', 'or', 'org'};

String _siteOf(String host) {
  final labels = host.toLowerCase().split('.');
  if (labels.length <= 2 || InternetAddress.tryParse(host) != null) {
    return host.toLowerCase();
  }
  final ending = labels.sublist(labels.length - 2);
  final wide =
      _shared.contains(ending.join('.')) ||
      ending[1].length == 2 && _generic.contains(ending[0]);
  return labels.sublist(labels.length - (wide ? 3 : 2)).join('.');
}
