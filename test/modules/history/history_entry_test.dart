import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/history_filters.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/history/history_entry.dart';

import '../../support/test_db.dart';

Chapter _chapter(
  String saved, {
  bool read = false,
  int? pages,
  String? duration,
}) => Chapter(
  mangaId: 1,
  name: 'Chapter 1',
  isRead: read,
  lastPageRead: saved,
  pageCount: pages,
  duration: duration,
);

Manga _title({String source = 'A', bool favorite = false}) => Manga(
  source: source,
  author: '',
  artist: '',
  genre: const [],
  imageUrl: '',
  lang: 'en',
  link: '/t',
  name: 'T',
  status: Status.ongoing,
  description: '',
  sourceId: 1,
  favorite: favorite,
);

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  String? told(ItemType kind, Chapter chapter) =>
      historyProgress(kind, chapter, l10n);

  test('a row says how far one got', () {
    const manga = ItemType.manga, anime = ItemType.anime;
    const novel = ItemType.novel;
    expect(told(manga, _chapter('12', pages: 30)), 'Page 12 of 30');
    expect(told(manga, _chapter('12')), 'Page 12');
    expect(told(manga, _chapter('12', pages: 9)), 'Page 12');
    expect(told(manga, _chapter('1', read: true, pages: 30)), 'Read');
    expect(told(manga, _chapter('3', read: true, pages: 30)), 'Page 3 of 30');
    expect(told(manga, _chapter('1')), isNull);

    expect(told(anime, _chapter('600000', duration: '1080000')), '8 min left');
    expect(
      told(anime, _chapter('0', duration: '5700000')),
      isNull,
      reason: 'not begun',
    );
    expect(
      told(anime, _chapter('600000', duration: '36000000')),
      '9 h 50 min left',
    );
    expect(told(anime, _chapter('90000')), '1:30 in');
    expect(told(anime, _chapter('0', read: true)), 'Watched');
    expect(told(anime, _chapter('1', read: true)), 'Watched');

    expect(told(novel, _chapter('0.62')), '62%');
    expect(told(novel, _chapter('1', read: true)), 'Read');
    expect(told(novel, _chapter('1')), isNull);
  });

  test('filters narrow by what is finished, kept and from where', () {
    final half = _chapter('12'), done = _chapter('1', read: true);
    bool keeps(HistoryFilters filters, Manga manga, Chapter chapter) =>
        filters.keeps(manga, chapter);

    const unfinished = HistoryFilters(unfinished: 1);
    expect(keeps(unfinished, _title(), half), isTrue);
    expect(keeps(unfinished, _title(), done), isFalse);
    expect(keeps(const HistoryFilters(unfinished: 2), _title(), done), isTrue);

    const kept = HistoryFilters(inLibrary: 1);
    const others = HistoryFilters(inLibrary: 2);
    expect(keeps(kept, _title(favorite: true), half), isTrue);
    expect(keeps(kept, _title(), half), isFalse);
    expect(keeps(others, _title(favorite: true), half), isFalse);

    const fromB = HistoryFilters(sources: {'B'});
    expect(keeps(fromB, _title(source: 'B'), half), isTrue);
    expect(keeps(fromB, _title(), half), isFalse);
  });

  test('the filters are kept and read back', () {
    const filters = HistoryFilters(unfinished: 1, sources: {'A'});
    final back = HistoryFilters.decode(filters.encode());
    expect(back.unfinished, 1);
    expect(back.inLibrary, 0);
    expect(back.sources, {'A'});
    expect(HistoryFilters.decode('not json').isOn, isFalse);
    expect(HistoryFilters.decode(null).isOn, isFalse);
  });

  test('a line of history says the chapter and how far, or what is next', () {
    const manga = ItemType.manga, anime = ItemType.anime;
    final next = Chapter(mangaId: 1, name: 'Chapter 2')..id = 2;
    String line(ItemType kind, Chapter chapter, [Chapter? after]) =>
        historyLine(_title()..itemType = kind, chapter, after, l10n);

    expect(line(manga, _chapter('12')), 'Chapter 1 · page 12');
    expect(line(manga, _chapter('12', pages: 30)), 'Chapter 1 · page 12 of 30');
    expect(line(manga, _chapter('', read: true), next), 'next: Chapter 2');
    expect(line(manga, _chapter('', read: true)), 'Chapter 1 · read');
    expect(
      historyLine(_title(), _chapter('', read: true), null, l10n, over: true),
      'Finished',
    );
    expect(line(ItemType.novel, _chapter('0.64')), 'Chapter 1 · 64% read');
    expect(line(anime, _chapter('', read: true)), 'Chapter 1 · watched');
    expect(line(manga, _chapter('3'), next), 'Chapter 1 · page 3');
  });

  test('an audiobook is heard', () async {
    final db = await openTestDb();
    final book = _title()
      ..itemType = ItemType.anime
      ..isLocalArchive = true;
    final file = _chapter('', read: true)..archivePath = 'Book/One.mp3';
    db.writeTxnSync(() {
      db.mangas.putSync(book);
      file.manga.value = book;
      db.chapters.putSync(file);
      file.manga.saveSync();
    });
    final saved = db.mangas.getSync(book.id!)!;
    expect(historyLine(saved, file, null, l10n), 'Chapter 1 · heard');
  });
}
