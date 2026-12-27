import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/l10n/generated/app_localizations_en.dart';
import 'package:mangayomi/models/listed_season.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/oauth.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/services/trackers/bangumi_tracker.dart';

import '../../support/web_answers.dart';

class _Account {
  TrackPreference read(dynamic provider) => TrackPreference(
    username: 'me',
    oAuth: jsonEncode(OAuth(accessToken: 't').toJson()),
  );
}

List<http.Request> _answer(Object Function(http.Request) body) {
  final asked = <http.Request>[];
  answerWeb((request) async {
    asked.add(request);
    final answer = body(request);
    return answer is http.Response
        ? answer
        : http.Response.bytes(utf8.encode(jsonEncode(answer)), 200);
  });
  return asked;
}

BangumiTracker _tracker(ItemType itemType) {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  final provider = bangumiTrackerProvider(
    syncId: 7,
    itemType: itemType,
    widgetRef: _Account(),
  ).notifier;
  container.listen(provider, (_, _) {});
  return container.read(provider);
}

Track _row(int read, {int? library, TrackStatus? status}) => Track(
  syncId: 7,
  mediaId: 5,
  libraryId: library,
  lastChapterRead: read,
  status: status ?? TrackStatus.watching,
  itemType: ItemType.anime,
);

void main() {
  test('says in time that the token runs out, and that it has', () {
    final now = DateTime(2027);
    TrackPreference until(Duration left) => TrackPreference(
      oAuth: jsonEncode(
        OAuth(
          accessToken: 't',
          expiresIn: now.add(left).millisecondsSinceEpoch,
        ).toJson(),
      ),
    );
    final en = AppLocalizationsEn();
    for (final (left, said) in [
      (const Duration(days: 31), null),
      (const Duration(days: 29, hours: 2), en.bangumi_token_runs_out(30)),
      (const Duration(hours: 5), en.bangumi_token_runs_out(1)),
      (const Duration(days: -20), en.tracker_token_expired('Bangumi')),
    ]) {
      final days = bangumiTokenDaysLeft(until(left), now: now);
      expect(
        days == null ? null : bangumiTokenText(en, days),
        said,
        reason: '$left left',
      );
    }
  });

  final episodes = {
    'total': 4,
    'data': [
      for (final (sort, type) in [(14, 2), (13, 2), (15, 0), (16, 0)])
        {
          'type': type,
          'episode': {'id': sort * 10, 'sort': sort},
        },
    ],
  };

  List<Object?> marks(List<http.Request> asked) => [
    for (final request in asked)
      if (request.method == 'PATCH') jsonDecode(request.body),
  ];

  test('an anime gets further by marking its first episodes', () async {
    final asked = _answer(
      (request) => request.method == 'GET' ? episodes : http.Response('', 204),
    );
    await _tracker(ItemType.anime)
        .update(_row(3, library: 5), false, before: _row(2, library: 5));
    expect(jsonDecode(asked.first.body), {'type': 3});
    expect(asked.first.url.path, '/v0/users/-/collections/5');
    expect(asked.first.headers['User-Agent'], startsWith('Mozilla/'));
    expect(marks(asked), [
      {
        'episode_id': [150],
        'type': 2,
      },
    ]);
  });

  test('set back by hand, the episodes after are unmarked', () async {
    final asked = _answer(
      (request) => request.method == 'GET' ? episodes : http.Response('', 204),
    );
    await _tracker(ItemType.anime)
        .update(_row(1, library: 5), false, before: _row(2, library: 5));
    expect(marks(asked), [
      {
        'episode_id': [140],
        'type': 0,
      },
    ]);
  });

  test('a book sends its two counts and the score', () async {
    final asked = _answer((request) => http.Response('', 204));
    await _tracker(ItemType.novel).update(
      _row(12, status: TrackStatus.reading)
        ..volumes = 2
        ..score = 8,
      true,
    );
    expect(jsonDecode(asked.single.body), {
      'type': 3,
      'rate': 8,
      'ep_status': 12,
      'vol_status': 2,
    });
  });

  test('a title not collected says how long it is', () async {
    _answer(
      (request) => request.url.path.startsWith('/v0/users/')
          ? http.Response('{"title":"Not Found"}', 404)
          : {'id': 5, 'eps': 0, 'total_episodes': 26},
    );
    final row = _row(0);
    expect(await _tracker(ItemType.anime).findLibItem(row, false), isNull);
    expect(row.totalChapter, 26);
    expect(row.trackingUrl, 'https://bgm.tv/subject/5');
  });

  test('a novel is searched among the books, its volumes left out', () async {
    final asked = _answer(
      (request) => {
        'data': [
          {'id': 1, 'name': '本', 'name_cn': '书', 'platform': '小说'},
          {'id': 2, 'name': '本 (1)', 'name_cn': '', 'platform': '小说'},
          {'id': 3, 'name': '漫', 'name_cn': '', 'platform': '漫画'},
        ],
      },
    );
    final found = await _tracker(ItemType.novel).search('本', true);
    expect(found.map((e) => (e.mediaId, e.title)), [(1, '书')]);
    expect(jsonDecode(asked.single.body)['filter'], {
      'type': [1],
    });
  });

  test('a novel on the list of books is told by its tags', () async {
    Map<String, Object> book(int id, String name, Map<String, int> tags) => {
      'ep_status': 3,
      'subject': {
        'id': id,
        'name': name,
        'tags': [
          for (final MapEntry(:key, :value) in tags.entries)
            {'name': key, 'count': value},
        ],
      },
    };
    _answer(
      (_) => {
        'total': 2,
        'data': [
          book(1, 'novel', {'轻小说': 40, '漫画': 3}),
          book(2, 'comic', {'漫画': 90, '小说改': 9}),
        ],
      },
    );
    for (final (kind, name) in const [
      (ItemType.novel, 'novel'),
      (ItemType.manga, 'comic'),
    ]) {
      final entries = await _tracker(kind).listed(TrackStatus.reading, true);
      expect(
        [for (final entry in entries) (entry.title, entry.lastChapterRead)],
        [(name, 3)],
      );
    }
  });

  test('lined up on Bangumi, the links with AniList stay where they are', () {
    const kept = [
      ListedSeason(aniListId: 1, name: 'One', begins: 1, episodes: 12),
      ListedSeason(aniListId: 2, name: 'Two', begins: 13, episodes: 12),
    ];
    const found = [
      ListedSeason(bangumiId: 7, name: '一', begins: 1, episodes: 12),
      ListedSeason(bangumiId: 8, name: '二', begins: 13, episodes: 13),
    ];
    final both = ListedSeason.decode(
      ListedSeason.encode(found.keeping(kept, 7)),
    );
    expect(both.map((s) => (s.name, s.aniListId, s.bangumiId)), [
      ('One', 1, 7),
      ('Two', 2, 8),
    ]);
  });
}
