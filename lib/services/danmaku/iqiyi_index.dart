import 'package:mangayomi/services/danmaku/danmaku_names.dart';
import 'package:mangayomi/services/danmaku/danmaku_platform.dart';
import 'package:mangayomi/services/http/service_net.dart';

class IqiyiIndex {
  IqiyiIndex(this.net);

  final ServiceNet net;
  final _asked = <String, Future<List<DanmakuShow>>>{};

  Future<List<DanmakuShow>> find(String name, DanmakuSite site) async {
    try {
      return [
        for (final show in await (_asked[name] ??= _ask(name)))
          if (show.site == site) show,
      ];
    } catch (_) {
      _asked.remove(name)?.ignore();
      rethrow;
    }
  }

  static final _slash = RegExp('%2F', caseSensitive: false);

  /// Keep iQIYI last, links to other sites can go through it
  static final _links = {
    DanmakuSite.tencent: RegExp(
      r'v\.qq\.com/(?:x/cover|detail/\w)/([0-9a-z]{15})',
    ),
    DanmakuSite.mango: RegExp(r'mgtv\.com/[hb]/([0-9]+)'),
    DanmakuSite.iqiyi: RegExp('tvid=[0-9]+'),
  };

  /// Row types: series, variety shows, films and other seasons
  static const _ofShows = {101, 102, 103, 112};

  Future<List<DanmakuShow>> _ask(String name) async {
    final j = await net.json(
      Uri.https('mesh.if.iqiyi.com', '/portal/lw/search/homePageV3', {
        'key': name,
        'current_page': '1',
        'mode': '1',
        'source': 'input',
        'pageNum': '1',
        'pageSize': '25',
        'pcv': '13.074.22699',
        'version': '13.074.22699',
        'u': '0' * 32,
      }),
      headers: const {
        'Origin': 'https://www.iqiyi.com',
        'Referer': 'https://www.iqiyi.com/',
      },
    );
    if ('${j['code']}' != '0') {
      throw ServiceFailure(ServiceTrouble.refused, 'code ${j['code']}');
    }
    return [
      for (final t in j['data']?['templates'] as List? ?? const [])
        if (_ofShows.contains(t['template']))
          for (final a in [
            ...?t['intentAlbumInfos'] as List?,
            if (t['albumInfo'] != null) t['albumInfo'],
          ])
            ?_show(a as Map),
    ];
  }

  DanmakuShow? _show(Map a) {
    final link = '${a['pageUrl']} ${a['playUrl']}'.replaceAll(_slash, '/');
    final site = _links.keys
        .where((site) => _links[site]!.hasMatch(link))
        .firstOrNull;
    final own = site == DanmakuSite.iqiyi;
    final id = own ? a['qipuId'] : _links[site]?.firstMatch(link)![1];
    // channel looks like 综艺,6
    final [channel, ...rest] = '${a['channel'] ?? ''}'.split(',');
    if (site == null || id == null || channel.isEmpty) return null;
    final issues = rest.firstOrNull == '6';
    final videos = a['videos'] as List? ?? const [];
    return DanmakuShow(
      site: site,
      id: '$id',
      title: plainText('${a['title']}'),
      kind: channel,
      year: int.tryParse('${a['year']?['value'] ?? a['superscript']}'),
      episodeCount: switch (a['totalNumber']) {
        final int n when !issues => n,
        _ => null,
      },
      // Flutter can't read AVIF, and the same picture is served as JPEG
      cover: '${a['img'] ?? ''}'.replaceFirst('.avif', '.jpg'),
      listed: !own
          ? null
          : videos.isEmpty && a['duration'] != null
          ? [
              DanmakuEpisode(
                id: '$id',
                title: plainText('${a['title']}'),
                seconds: _seconds(a),
              ),
            ]
          : [
              for (final v in videos)
                if ((v['qipuId'] ?? 0) != 0)
                  DanmakuEpisode(
                    number: issues ? null : int.tryParse('${v['number']}'),
                    id: '${v['qipuId']}',
                    title: '${(issues ? null : v['subtitle']) ?? v['title']}',
                    day: dayIn(v['year']),
                    seconds: _seconds(v as Map),
                  ),
            ],
    );
  }

  static int _seconds(Map row) => ((row['duration'] ?? 0) as num) ~/ 1000;
}
