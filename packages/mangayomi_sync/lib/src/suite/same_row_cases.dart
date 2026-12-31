import 'package:matcher/expect.dart';

import 'sync_suite.dart';

extension SameRowCases on SyncSuite {
  void sameRowCases() {
    test('a title two devices added apart becomes one', () {
      engine.handle({
        'manga': [manga(1)],
      });

      final fromB = engine.handle({
        'manga': [manga(2)],
        'chapters': [chapter(22, 2)],
      });
      expect(fromB['mangaClientIdRemap'], {'2': 1});

      engine.handle({
        'chapters': [chapter(23, 2, url: '/c2')],
      });
      final all = engine.handle({});
      expect(ids(all, 'manga'), [1]);
      expect(
        [for (final c in all['chapters'] as List) c['mangaClientId']],
        [1, 1],
      );
    });

    test('a title in two languages stays two', () {
      Map<String, dynamic> in_(int id, String? lang) => {
        ...manga(id),
        'lang': ?lang,
      };
      engine.handle({
        'manga': [in_(1, 'en')],
      });
      final fromB = engine.handle({
        'manga': [in_(2, 'fr')],
        'chapters': [chapter(22, 2)],
      });
      expect(fromB['mangaClientIdRemap'], isNull);

      expect(
        engine.handle({
          'manga': [in_(3, 'fr'), in_(4, 'en')],
        })['mangaClientIdRemap'],
        {'3': 2, '4': 1},
      );
      final all = engine.handle({});
      expect(ids(all, 'manga'), unorderedEquals([1, 2]));
      expect((all['chapters'] as List).single['mangaClientId'], 2);

      expect(
        engine.handle({
          'manga': [in_(5, null)],
        })['mangaClientIdRemap'],
        {'5': anyOf(1, 2)},
      );
    });

    test('a chapter two devices tracked apart becomes one', () {
      engine.handle({
        'manga': [manga(1)],
        'chapters': [chapter(11, 1)],
      });
      final fromB = engine.handle({
        'chapters': [chapter(12, 1, updatedAt: 20, isRead: true)],
        'histories': [
          {
            'clientId': 31,
            'mangaClientId': 1,
            'chapterClientId': 12,
            'itemType': 'MANGA',
            'updatedAt': 20,
          },
        ],
      });
      expect(fromB['chapterClientIdRemap'], {'12': 11});

      final all = engine.handle({});
      expect(ids(all, 'chapters'), [11]);
      expect((all['chapters'] as List).single['isRead'], isTrue);
      expect((all['histories'] as List).single['chapterClientId'], 11);
    });

    test('a title has one link with each tracker', () {
      Map<String, dynamic> link(
        int id, {
        int tracker = 2,
        int updatedAt = 10,
      }) => {
        'clientId': id,
        'mangaClientId': 1,
        'syncId': tracker,
        'status': 'READING',
        'itemType': 'MANGA',
        'updatedAt': updatedAt,
      };
      engine.handle({
        'manga': [manga(1)],
        'tracks': [link(41), link(42, tracker: 1)],
      });
      final fromB = engine.handle({
        'tracks': [link(43, updatedAt: 20)],
      });
      expect(fromB['trackClientIdRemap'], {'43': 41});
      expect(ids(engine.handle({}), 'tracks'), [42, 41]);

      engine.handle({
        'deleted': {
          'tracks': [43],
        },
      });
      expect(ids(engine.handle({}), 'tracks'), [42]);

      final anew = engine.handle({
        'tracks': [link(44, tracker: 1, updatedAt: 30)],
        'deleted': {
          'tracks': [42],
        },
      });
      expect(anew['trackClientIdRemap'], {'44': 42});
      final kept = engine.handle({})['tracks'] as List;
      expect((kept.single['clientId'], kept.single['updatedAt']), (42, 30));

      engine.handle({
        'tracks': [
          {...link(45, tracker: 3), 'mediaId': 7, 'unlisted': true},
        ],
      });
      engine.handle({
        'tracks': [
          {
            ...link(46, tracker: 3, updatedAt: 40),
            'mediaId': 8,
            'unlisted': true,
          },
        ],
      });
      final matched = (engine.handle({})['tracks'] as List).firstWhere(
        (row) => row['syncId'] == 3,
      );
      expect(matched['mediaId'], 8);
    });

    test('a category two devices made apart becomes one, with its titles', () {
      Map<String, dynamic> category(int id, int at, {String kind = 'MANGA'}) =>
          {
            'clientId': id,
            'name': 'Reading',
            'forItemType': kind,
            'updatedAt': at,
          };
      final a = engine.handle({
        'categories': [category(1, 30)],
      });
      now += 10;
      final fromB = engine.handle({
        'since': a['syncedAt'],
        'categories': [category(2, 20), category(3, 20, kind: 'ANIME')],
        'manga': [
          {
            ...manga(5),
            'categoryClientIds': [2],
          },
        ],
      });
      expect(fromB['categoryClientIdRemap'], {'2': 1});

      final all = engine.handle({});
      expect(ids(all, 'categories'), unorderedEquals([1, 3]));
      expect((all['manga'] as List).single['categoryClientIds'], [1]);

      engine.handle({
        'categories': [
          category(4, 50),
          {...category(1, 50), 'name': 'Finished'},
        ],
      });
      final after = (engine.handle({})['categories'] as List).cast<Map>();
      expect(
        {for (final c in after) c['clientId']: c['name']},
        {1: 'Finished', 3: 'Reading', 4: 'Reading'},
      );
    });

    test('a word saved on two devices becomes one', () {
      Map<String, dynamic> word(
        int id,
        int at, {
        String sentence = 'He ran.',
      }) => {
        'clientId': id,
        'word': 'ran',
        'sentence': sentence,
        'meaning': 'from $id',
        'updatedAt': at,
      };
      engine.handle({
        'words': [word(1, 10)],
      });
      final fromB = engine.handle({
        'words': [word(2, 20), word(3, 20, sentence: 'She ran.')],
      });
      expect(fromB['wordClientIdRemap'], {'2': 1});
      final all = (engine.handle({})['words'] as List).cast<Map>();
      expect(
        {for (final w in all) w['clientId']: w['meaning']},
        {1: 'from 2', 3: 'from 3'},
      );
    });

    test('a chapter in front of a newer text file is one of its own', () {
      Map<String, dynamic> section(int id, String name, int at, int date) => {
        ...chapter(id, id < 20 ? 1 : 2, url: 's$at'),
        'name': name,
        'archivePath': 'Books/Novel.txt',
        'updatedAt': date,
      };
      Map<String, dynamic> novel(int id) => {
        ...manga(id, link: 'Books/Novel'),
        'source': 'local',
        'itemType': 'NOVEL',
        'isLocalArchive': true,
        'favorite': true,
      };
      engine.handle({
        'manga': [novel(1)],
        'chapters': [section(11, 'One', 0, 20), section(12, 'Two', 1, 20)],
      });
      final newer = engine.handle({
        'chapters': [
          section(13, 'Preface', 0, 30),
          section(12, 'Two', 2, 30),
          {...section(11, 'One', 1, 31), 'isRead': true},
        ],
      });
      expect(newer['chapterClientIdRemap'], isNull);
      expect(ids(engine.handle({}), 'chapters'), unorderedEquals([11, 12, 13]));

      final other = engine.handle({
        'manga': [novel(2)],
        'chapters': [section(23, 'Preface', 0, 30), section(21, 'One', 1, 30)],
      });
      expect(other['chapterClientIdRemap'], {'23': 13, '21': 11});
    });

    test('the volumes of a local title keep their chapters apart', () {
      Map<String, dynamic> series(int id, String folder) => {
        ...manga(id, link: '$folder/Series'),
        'localKey': 'Series',
        'source': 'local',
        'itemType': 'NOVEL',
        'isLocalArchive': true,
        'favorite': true,
      };
      Map<String, dynamic> section(int id, int title, String file) => {
        ...chapter(id, title, url: 'item1', isRead: true),
        'archivePath': file,
      };
      final fromA = engine.handle({
        'manga': [series(1, 'Books')],
        'chapters': [
          section(11, 1, 'Books/Series/Vol 1.epub'),
          section(12, 1, 'Books/Series/Vol 2.epub'),
        ],
      });
      expect(fromA['chapterClientIdRemap'], isNull);

      final fromB = engine.handle({
        'manga': [series(2, 'Novels')],
        'chapters': [section(22, 2, 'Novels/Series/Vol 2.epub')],
      });
      expect(fromB['mangaClientIdRemap'], {'2': 1});
      expect(fromB['chapterClientIdRemap'], {'22': 12});
      expect(ids(engine.handle({}), 'chapters'), [11, 12]);

      final other = engine.handle({
        'manga': [
          {...series(4, 'Comics'), 'localKey': ''},
        ],
      });
      expect(other['mangaClientIdRemap'], isNull);

      store.transaction(
        () => store.put(
          store.get('manga', 1)!
            ..naturalKey = 'NOVEL\u001flocal\u001fBooks/Series',
        ),
      );
      final fromC = engine.handle({
        'manga': [series(3, 'Books')],
      });
      expect(fromC['mangaClientIdRemap'], {'3': 1});
    });
  }
}
