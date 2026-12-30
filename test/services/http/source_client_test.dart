import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/http/cf_proxy_store.dart';
import 'package:mangayomi/services/http/site_cookies.dart';
import 'package:mangayomi/services/http/source_client.dart';

import '../../support/test_db.dart';

final _page = Uri.parse('https://guarded.example/api');

void main() {
  late HttpServer proxy;

  setUpAll(() async {
    await openTestDb();
    // Else the test binding answers the bypass proxy's request itself
    HttpOverrides.global = null;
    proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    proxy.listen((r) async {
      await r.drain<void>();
      r.response.write(
        jsonEncode({
          'status': 'ok',
          'solution': {
            'userAgent': 'Proxy',
            'cookies': [
              {'name': 'cf_clearance', 'value': 'passed'},
            ],
          },
        }),
      );
      await r.response.close();
    });
    CfProxyStore.setUrl('http://127.0.0.1:${proxy.port}/v1');
  });
  tearDownAll(() => proxy.close(force: true));
  setUp(
    () => settingsRepository.update(
      (s) => s.cookiesList = [
        MCookie(host: _page.host, cookie: 'session=mine; cf_clearance=old'),
      ],
    ),
  );

  for (final (guard, headers, body) in [
    ('Cloudflare', {'cf-mitigated': 'challenge'}, ''),
    ('DDoS-Guard', {'server': 'ddos-guard'}, '<script src="/ddos-guard/js">'),
  ]) {
    test("a request met by $guard's check goes out again whole", () async {
      final asked = <Request>[];
      final client = SourceClient(
        MockClient((request) async {
          asked.add(request);
          return request.headers['cookie']!.contains('cf_clearance=passed')
              ? Response('in', 200, request: request)
              : Response(body, 403, headers: headers, request: request);
        }),
      );

      final streamed = await client.send(
        Request('POST', _page)
          ..headers['x-source'] = 'yes'
          ..body = 'the question',
      );
      expect(await streamed.stream.bytesToString(), 'in');
      expect((await client.get(_page)).body, 'in');

      expect(asked, hasLength(3));
      expect(asked[1].body, 'the question');
      expect(asked[1].headers['x-source'], 'yes');
      expect(asked[1].headers['user-agent'], 'Proxy');
      expect(SiteCookies.header('$_page'), {
        'cookie': 'session=mine; cf_clearance=passed',
      });
    });
  }

  test('a check that never passes is answered after two tries', () async {
    var asked = 0;
    final client = SourceClient(
      MockClient((request) async {
        asked++;
        return Response('no', 403, headers: {'cf-mitigated': 'challenge'});
      }),
    );
    final answer = await client.get(_page);
    expect((answer.statusCode, answer.body, asked), (403, 'no', 3));
  });
}
