import 'package:mangayomi/models/danmaku.dart';
import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/show_issue.dart';
import 'package:mangayomi/services/show_kind.dart';

enum DanmakuSite {
  bilibili('Bilibili'),
  tencent('Tencent Video'),
  iqiyi('iQIYI'),
  mango('Mango TV'),
  youku('Youku');

  const DanmakuSite(this.label);
  final String label;
}

class DanmakuShow {
  const DanmakuShow({
    required this.site,
    required this.id,
    required this.title,
    this.kind = '',
    this.year,
    this.episodeCount,
    this.cover = '',
    this.data = const {},
    this.listed,
  });

  factory DanmakuShow.fromJson(DanmakuSite site, Map json) => DanmakuShow(
    site: site,
    id: '${json['id']}',
    title: '${json['title']}',
    kind: '${json['kind'] ?? ''}',
    year: (json['year'] as num?)?.toInt(),
    cover: '${json['cover'] ?? ''}',
    data: (json['data'] as Map?)?.cast<String, dynamic>() ?? const {},
  );

  final DanmakuSite site;
  final String id;
  final String title;

  final String kind;
  final int? year, episodeCount;

  final String cover;
  final Map<String, dynamic> data;

  final List<DanmakuEpisode>? listed;

  ShowKind? get isA => showKindOf(kind.split(RegExp('[·,/ ]+')));

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (kind.isNotEmpty) 'kind': kind,
    'year': ?year,
    if (cover.isNotEmpty) 'cover': cover,
    if (data.isNotEmpty) 'data': data,
  };

  bool numbers(List<DanmakuEpisode> list) =>
      isA != ShowKind.variety &&
      list.where((e) => e.number != null).length * 2 > list.length;
}

class DanmakuEpisode {
  const DanmakuEpisode({
    this.number,
    required this.id,
    this.title = '',
    this.day,
    this.seconds = 0,
    this.begins = 0,
    this.ends = 0,
    this.data = const {},
  });

  final int? number;
  final String id;

  final String title;

  final DateTime? day;

  final int seconds;

  final int begins, ends;
  final Map<String, dynamic> data;

  DanmakuEpisode timed({int? seconds, int? begins, int? ends}) =>
      DanmakuEpisode(
        number: number,
        id: id,
        title: title,
        day: day,
        seconds: seconds ?? this.seconds,
        begins: begins ?? this.begins,
        ends: ends ?? this.ends,
        data: data,
      );
}

class DanmakuPart {
  const DanmakuPart(this.from, this.to, this.fetch);
  final int from, to;
  final Future<List<Danmaku>> Function() fetch;
}

abstract class DanmakuPlatform {
  DanmakuPlatform(this.net);

  final ServiceNet net;
  DanmakuSite get site;

  List<String> get hosts;

  Future<List<DanmakuShow>> search(String name);

  Future<List<DanmakuShow>> searchBeside(String name) async => const [];

  Future<List<DanmakuEpisode>> episodes(
    DanmakuShow show, {
    int? around,
    ShowIssue? issue,
  });

  Future<DanmakuEpisode> measured(DanmakuEpisode episode) async => episode;

  Future<DanmakuEpisode> framed(
    DanmakuShow show,
    DanmakuEpisode episode,
  ) async => episode;

  Future<List<DanmakuPart>> parts(
    DanmakuShow show,
    DanmakuEpisode episode,
    int seconds,
  );
}

final _episodeNumber = RegExp(
  r'^\s*(?:([0-9]{1,4})\s*$|第\s*([0-9]{1,4})\s*[集话話回])|'
  r'第\s*([0-9]{1,4})\s*[集话話回]\s*$',
);

int? numberIn(String label) {
  final m = _episodeNumber.firstMatch(label);
  return m == null ? null : int.parse((m[1] ?? m[2] ?? m[3])!);
}

final _day = RegExp(
  r'^\s*((?:199|20[0-9])[0-9])-?([01][0-9])-?([0-3][0-9])(?![0-9])',
);

/// Sites use 1970-01-01 for no date
DateTime? dayIn(Object? text) {
  final m = _day.firstMatch('$text');
  return m == null
      ? null
      : DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

int clockSeconds(String text) => text
    .split(':')
    .fold(0, (total, part) => total * 60 + (int.tryParse(part) ?? 0));
