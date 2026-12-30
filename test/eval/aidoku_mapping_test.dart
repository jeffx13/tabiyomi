import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/aidoku/filters.dart';
import 'package:mangayomi/eval/aidoku/mapping.dart';
import 'package:mangayomi/eval/aidoku/preferences.dart';
import 'package:mangayomi/eval/aidoku/service.dart';
import 'package:mangayomi/eval/aidoku/setting.dart';
import 'package:mangayomi/eval/model/filter.dart' show selectGenreFilter;
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/src/rust/api/aidoku_wasm.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';

void main() {
  test('the filters a source made as it was installed stand before those of '
      'its package', () {
    final package = Archive()
      ..addFile(
        ArchiveFile.string(
          'filters.json',
          jsonEncode([
            {'type': 'text', 'id': 'author', 'title': 'Author'},
          ]),
        ),
      );
    final made = appFiltersOf([
      aidokuFilterOf({
        'type': 'multi-select',
        'id': 'genre',
        'title': 'Genre',
        'options': ['Action'],
      }),
    ]);
    final source = Source(id: 1, name: 'Own')
      ..sourceCode = base64Encode(ZipEncoder().encode(package))
      ..filterList = jsonEncode(made.toJson());
    final filters = AidokuExtensionService(source).getFilterList().filters;
    expect(selectGenreFilter(filters, 'Action'), isTrue);

    source.filterList = null;
    final own = AidokuExtensionService(source).getFilterList().filters;
    expect(own.single.name, 'Author');
  });

  test('a stepper offers its last step too, in short numbers', () {
    final row = aidokuPreferences(
      [
        AidokuSetting(
          key: 'gap',
          title: 'Gap',
          kind: const StepperSetting(
            minimumValue: 0,
            maximumValue: 0.3,
            stepValue: 0.1,
            defaultValue: 0.2,
          ),
        ),
      ],
      'k',
      1,
    ).single.listPreference!;
    expect(row.entries, ['0', '0.1', '0.2', '0.3']);
    expect(row.valueIndex, 2);
  });

  test("a chapter's name tells its number, which the app reads from it", () {
    const small = 12.100000381469727;
    for (final (volume, number, title, name, read) in [
      (2.0, 12.0, 'The Beginning', 'Vol.2 Ch.12 - The Beginning', 12.0),
      (null, small, 'The Beginning', 'Ch.12.1 - The Beginning', 12.1),
      (null, 12.0, null, 'Chapter 12', 12.0),
      (2.0, 12.0, '', 'Vol.2 Ch.12', 12.0),
      (
        null,
        12.0,
        'Chapter 12: The Beginning',
        'Chapter 12: The Beginning',
        12.0,
      ),
      (null, 12.0, '100 Years', 'Ch.12 - 100 Years', 12.0),
      (null, 2.0, 'The 3rd Year', 'Ch.2 - The 3rd Year', 2.0),
      (null, null, 'Oneshot', 'Oneshot', null),
      (null, -1.0, 'Extra', 'Extra', null),
      (null, null, null, 'Chapter', null),
    ]) {
      final told = aidokuMangaOf(
        AidokuManga(
          sourceKey: '',
          key: 'm',
          title: 'Book',
          status: 0,
          contentRating: 0,
          viewer: 0,
          updateStrategy: 0,
          chapters: [
            AidokuChapter(
              key: 'c',
              title: title,
              chapterNumber: number,
              volumeNumber: volume,
              locked: false,
            ),
          ],
        ),
        'm',
      ).chapters!.single;
      expect(told.name, name);
      expect(
        ChapterRecognition().rawSeasonAndNumber('Book', told.name!).$2,
        read,
        reason: name,
      );
    }
  });
}
