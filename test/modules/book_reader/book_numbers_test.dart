import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/l10n/generated/app_localizations_en.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/book_reader/book_numbers.dart';
import 'package:mangayomi/modules/book_reader/open_book.dart';
import 'package:mangayomi/modules/reader_common/novel_reader_controller_provider.dart';

class _Reading extends Fake implements NovelReaderController {
  _Reading(this.chapter);

  @override
  final Chapter chapter;
}

OpenBook _novel(List<String> names) {
  final manga = Manga(
    source: 'src',
    author: '',
    artist: '',
    genre: const [],
    imageUrl: '',
    lang: 'en',
    link: '/novel',
    name: 'A Novel',
    status: Status.unknown,
    description: '',
    sourceId: 1,
    itemType: ItemType.novel,
  );
  final rows = [
    for (final (i, name) in names.indexed)
      Chapter(id: i + 1, mangaId: 1, name: name, url: '/$i')
        ..manga.value = manga,
  ];
  final providers = ProviderContainer();
  addTearDown(providers.dispose);
  return OpenBook(_Reading(rows.first), providers)..rows = rows;
}

void main() {
  final l10n = AppLocalizationsEn();
  String? line(OpenBook book, int row) =>
      BookNumbers.lineFor(l10n, book, {'index': row});

  test("a chapter's own number counts, not its place among those left", () {
    final book = _novel(['Chapter 51', 'Interlude', 'Chapter 52']);
    expect(
      [
        for (final row in [0, 1, 2, 3]) BookNumbers.shownFor(book, row),
      ],
      ['51', '', '52', ''],
    );
    expect([line(book, 0), line(book, 1)], ['Ch. 51', '']);
  });

  test('a whole novel, and one without numbers, count by place', () {
    expect(line(_novel(['Chapter 1', 'Chapter 2']), 1), 'Chapter 2 of 2');
    expect(line(_novel(['Arrival', 'The Marsh']), 1), 'Chapter 2 of 2');
  });
}
