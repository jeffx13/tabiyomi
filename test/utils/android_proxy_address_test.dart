import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/android_proxy_address.dart';

void main() {
  test('adds the scheme and port to a bare IPv4 address or localhost', () {
    expect(
      normalizeAndroidProxyAddress('192.168.1.5'),
      'http://192.168.1.5:8080',
    );
    expect(normalizeAndroidProxyAddress('localhost'), 'http://localhost:8080');
  });

  test('keeps a given port, a hostname and an https scheme', () {
    expect(
      normalizeAndroidProxyAddress('10.0.0.5:9000'),
      'http://10.0.0.5:9000',
    );
    expect(normalizeAndroidProxyAddress('10.0.0.5:80'), 'http://10.0.0.5:80');
    expect(
      normalizeAndroidProxyAddress('https://10.0.0.5:443/'),
      'https://10.0.0.5:443',
    );
    expect(
      normalizeAndroidProxyAddress('https://example.com/'),
      'https://example.com',
    );
  });

  test('a password of digits is no port', () {
    expect(
      normalizeAndroidProxyAddress('user:2024@192.168.1.5'),
      'http://user:2024@192.168.1.5:8080',
    );
  });

  test('an empty address stays unset', () {
    expect(normalizeAndroidProxyAddress('  '), '');
    expect(normalizeAndroidProxyAddress('/'), '');
    expect(isValidAndroidProxyAddress(''), isTrue);
  });

  test('rejects text with no host', () {
    expect(isValidAndroidProxyAddress('http://'), isFalse);
    expect(isValidAndroidProxyAddress('10.0.0.5'), isTrue);
  });
}
