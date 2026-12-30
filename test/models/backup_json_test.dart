import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/book_annotation.dart';
import 'package:mangayomi/models/category.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/custom_button.dart';
import 'package:mangayomi/models/download.dart';
import 'package:mangayomi/models/history.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/track.dart';
import 'package:mangayomi/models/track_preference.dart';
import 'package:mangayomi/models/update.dart';
import 'package:mangayomi/models/vocabulary_word.dart';

typedef _Json = Map<String, dynamic>;

final _models =
    <(CollectionSchema<dynamic>, _Json Function(_Json), Map<String, String>)>[
      (MangaSchema, (j) => Manga.fromJson(j).toJson(), {}),
      (
        ChapterSchema,
        (j) => Chapter.fromJson(j).toJson(),
        {
          'pageSpot': 'where this device left a strip',
          'pageSpotAt': 'goes with pageSpot',
          'fileStamp': 'the file as this device last saw it',
        },
      ),
      (CategorySchema, (j) => Category.fromJson(j).toJson(), {}),
      (
        TrackSchema,
        (j) => Track.fromJson(j).toJson(),
        {
          'pendingSync': 'still to be sent by this device',
          'changedByHand': 'goes with pendingSync',
          'declinedAt': 'what this device was told not to mark',
        },
      ),
      (TrackPreferenceSchema, (j) => TrackPreference.fromJson(j).toJson(), {}),
      (HistorySchema, (j) => History.fromJson(j).toJson(), {}),
      (UpdateSchema, (j) => Update.fromJson(j).toJson(), {}),
      (
        DownloadSchema,
        (j) => Download.fromJson(j).toJson(),
        {'error': "why this device's last attempt failed"},
      ),
      (
        SourceSchema,
        (j) => Source.fromJson(j).toJson(),
        {'isTorrent': 'worked out from typeSource'},
      ),
      (
        SourcePreferenceSchema,
        (j) => SourcePreference.fromJson(j).toJson(),
        {},
      ),
      (
        SourcePreferenceStringValueSchema,
        (j) => SourcePreferenceStringValue.fromJson(j).toJson(),
        {},
      ),
      (CustomButtonSchema, (j) => CustomButton.fromJson(j).toJson(), {}),
      (VocabularyWordSchema, (j) => VocabularyWord.fromJson(j).toJson(), {}),
      (
        ReadingDaySchema,
        (j) => ReadingDay.fromJson(j).toJson(),
        {'own': 'says which device made the row'},
      ),
      (SettingsSchema, (j) => Settings.fromJson(j).toJson(), {}),
    ];

Object _sample(
  PropertySchema property,
  Map<String, Schema<dynamic>> embedded,
  int which,
) {
  final PropertySchema(:type, :enumMap, :target) = property;
  if (enumMap != null) {
    final value = enumMap.values.elementAt(enumMap.length - 1 - which);
    return type.name.endsWith('List') ? [value] : value as Object;
  }
  Map<String, Object> object() => {
    for (final MapEntry(:key, :value) in embedded[target]!.properties.entries)
      if (key != 'hashCode') key: _sample(value, embedded, which),
  };
  return switch (type) {
    IsarType.bool => which == 0,
    IsarType.byte || IsarType.int || IsarType.long => which + 1,
    IsarType.float || IsarType.double => which + 1.5,
    IsarType.string => 'x$which',
    IsarType.object => object(),
    IsarType.boolList => [which == 0],
    IsarType.byteList || IsarType.intList || IsarType.longList => [which + 1],
    IsarType.floatList || IsarType.doubleList => [which + 1.5],
    IsarType.stringList => ['x$which'],
    IsarType.objectList => [object()],
    IsarType.dateTime || IsarType.dateTimeList => throw UnsupportedError(
      'no sample for ${property.name}',
    ),
  };
}

Object? _decoded(Object? value) => jsonDecode(jsonEncode(value));

void main() {
  for (final (schema, read, leftOut) in _models) {
    test('every ${schema.name} field survives its JSON', () {
      expect(schema.properties.keys, containsAll(leftOut.keys));
      for (final which in [0, 1]) {
        final held = {
          for (final MapEntry(:key, :value) in schema.properties.entries)
            if (key != 'hashCode' && !leftOut.containsKey(key))
              key: _sample(value, schema.embeddedSchemas, which),
        };
        final again = read(_decoded(held) as _Json);
        expect({for (final key in held.keys) key: _decoded(again[key])}, held);
      }
    });
  }

  test('every annotation field survives its JSON', () {
    final fields = [
      for (final match
          in RegExp(r'^  final [\w?]+ (\w+);', multiLine: true).allMatches(
            File('lib/models/book_annotation.dart')
                .readAsStringSync()
                .split('\n}\n')
                .first,
          ))
        match[1]!,
    ];
    final held = <String, Object>{
      'id': 'a',
      'cfi': 'epubcfi(/6/4)',
      'sectionId': 's',
      'kind': 'highlight',
      'text': 'Once',
      'color': 'green',
      'underline': true,
      'note': 'Why?',
      'page': '7',
      'created': 1,
      'updated': 2,
    };
    expect(fields.toSet(), {...held.keys, 'deleted'});
    expect(BookAnnotation.fromJson(_decoded(held) as _Json).toJson(), held);
    final gone = BookAnnotation.fromJson(held).asDeleted(3).toJson();
    final back = BookAnnotation.fromJson(_decoded(gone) as _Json);
    expect((back.deleted, back.updated, back.id), (true, 3, 'a'));
  });
}
