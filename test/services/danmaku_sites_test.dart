import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangayomi/services/danmaku/danmaku_platform.dart';
import 'package:mangayomi/services/danmaku/iqiyi_danmaku.dart';
import 'package:mangayomi/services/danmaku/iqiyi_index.dart';
import 'package:mangayomi/services/danmaku/mango_danmaku.dart';
import 'package:mangayomi/services/danmaku/tencent_danmaku.dart';
import 'package:mangayomi/services/http/service_net.dart';

ServiceNet _net(String text) => ServiceNet(
  client: MockClient((_) async => http.Response.bytes(utf8.encode(text), 200)),
);

void main() {
  Map<String, dynamic> list(List<String> titles) => {
    'itemList': [
      for (final title in titles)
        {
          'doc': {'id': 'mzc00200${title.hashCode.abs() % 100000000}abc'},
          'videoInfo': {
            'title': '<em>$title</em>',
            'typeName': '综艺',
            'year': 0,
          },
        },
    ],
  };

  test('Tencent names what it found before what is like it', () async {
    final net = _net(
      jsonEncode({
        'ret': 0,
        'data': {
          'areaBoxList': [
            {
              'boxId': '3505',
              ...list(['五十公里桃花坞 第6季']),
            },
            {
              'boxId': 'MainNeed',
              ...list(['现在就出发 第4季']),
            },
          ],
          'normalList': list(['现在就出发 第3季']),
        },
      }),
    );
    final shows = await TencentDanmaku(net, IqiyiIndex(net)).search('x');
    expect(
      [for (final show in shows) (show.title, show.year)],
      [('现在就出发 第4季', null), ('现在就出发 第3季', null), ('五十公里桃花坞 第6季', null)],
    );
  });

  test("iQIYI's older issues are asked for where the search names only the "
      'latest', () async {
    const show = DanmakuShow(
      site: DanmakuSite.iqiyi,
      id: '7',
      title: 'Show',
      kind: '综艺',
      listed: [DanmakuEpisode(id: '30', title: '第30期')],
    );
    final net = _net(
      jsonEncode({
        'data': {
          '2026': [
            for (final n in [3, 30]) {'tvId': n, 'shortTitle': '第$n期'},
          ],
        },
      }),
    );
    final episodes = await IqiyiDanmaku(net, IqiyiIndex(net)).episodes(show);
    expect([for (final e in episodes) e.id], ['3', '30']);

    final down = ServiceNet(
      client: MockClient((_) async => http.Response('', 503)),
    );
    expect(
      await IqiyiDanmaku(down, IqiyiIndex(down)).episodes(show),
      show.listed,
    );
  });

  test('where an opening is over and an ending starts is read', () async {
    const episode = DanmakuEpisode(id: 'v', seconds: 2730);
    Future<(int, int)> of(
      DanmakuPlatform Function(ServiceNet) at,
      String text,
    ) => at(_net(text))
        .framed(
          const DanmakuShow(site: DanmakuSite.tencent, id: 's', title: ''),
          episode,
        )
        .then((e) => (e.begins, e.ends));
    DanmakuPlatform tencent(ServiceNet net) =>
        TencentDanmaku(net, IqiyiIndex(net));
    DanmakuPlatform mango(ServiceNet net) => MangoDanmaku(net, IqiyiIndex(net));

    String fields(String head, String tail) =>
        'QZOutputJson={"results":[{"fields":'
        '{"head_time":"$head","tail_time":"$tail"}}]};';
    expect(await of(tencent, fields('93', '142')), (93, 2588));
    expect(await of(tencent, fields('0', '1')), (0, 0));
    expect(
      await of(
        mango,
        jsonEncode({
          'data': {
            'point': [
              {'pointType': 0, 'pointStart': 30},
              {'pointType': 1, 'pointStart': 88},
              {'pointType': 2, 'pointStart': 2600},
            ],
          },
        }),
      ),
      (88, 2600),
    );
  });

  test('a host the network does not know is looked up elsewhere', () async {
    var here = 0, there = 0;
    final net = ServiceNet(
      client: MockClient((_) async {
        here++;
        throw const SocketException('Failed host lookup');
      }),
      elsewhere: MockClient((_) async {
        there++;
        return http.Response('ok', 200);
      }),
    );
    final uri = Uri.parse('https://unknown-to-the-router.test/');
    expect(await net.text(uri), 'ok');
    expect(await net.text(uri), 'ok');
    expect((here, there), (1, 2));
  });
}
