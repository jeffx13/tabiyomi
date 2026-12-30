// Must match the server's schema, only these fields get stored
import 'dart:convert';

class SyncRequestInvalid implements Exception {
  SyncRequestInvalid(this.message);

  final String message;

  @override
  String toString() => 'SyncRequestInvalid: $message';
}

const syncEntities = [
  'categories',
  'manga',
  'chapters',
  'tracks',
  'histories',
  'updates',
  'words',
  'picks',
  'readingDays',
];

const maxRowsPerEntity = 5000;

const _maxSafeInteger = 9007199254740991;
const _maxCategoriesPerManga = 200;
const _maxGenres = 200;

const _maxSettingsLength = 1048576;

/// Never truncate, sources find the manga by its link
const _maxLink = 65536;

const _maxPosition = 4096;

const _maxPicks = 4096;

const _maxAnnotations = 262144;

// Each list follows the order of the app's matching enum
const wireItemTypes = ['MANGA', 'ANIME', 'NOVEL'];
const wireStatuses = [
  'ONGOING',
  'COMPLETED',
  'CANCELED',
  'UNKNOWN',
  'ON_HIATUS',
  'PUBLISHING_FINISHED',
];
const wireTrackStatuses = [
  'READING',
  'COMPLETED',
  'ON_HOLD',
  'DROPPED',
  'PLAN_TO_READ',
  'RE_READING',
  'WATCHING',
  'PLAN_TO_WATCH',
  'RE_WATCHING',
];

enum _Kind {
  clientId,
  integer,
  number,
  boolean,
  text,
  itemType,
  status,
  trackStatus,
  texts,
  clientIds,
  webUrl,
}

enum _Fit {
  refuse,

  clip,

  drop,

  /// Devices read a missing field as unknown and keep their own value
  omit,
}

class _Field {
  const _Field(
    this.name,
    this.kind, {
    this.required = false,
    this.nullable = true,
    this.max = 0,
    this.fit = _Fit.refuse,
  });

  final String name;
  final _Kind kind;
  final bool required;
  final bool nullable;

  final int max;

  final _Fit fit;

  bool fits(String text) =>
      text.length <= max &&
      (kind != _Kind.webUrl ||
          text.isEmpty ||
          RegExp(r'^https?://').hasMatch(text));
}

const _clientId = _Field(
  'clientId',
  _Kind.clientId,
  required: true,
  nullable: false,
);
const _mangaClientId = _Field(
  'mangaClientId',
  _Kind.clientId,
  required: true,
  nullable: false,
);
const _updatedAt = _Field(
  'updatedAt',
  _Kind.number,
  required: true,
  nullable: false,
);

const _readOn = _Field('readOn', _Kind.text, max: 200, fit: _Fit.omit);
const _itemType = _Field(
  'itemType',
  _Kind.itemType,
  required: true,
  nullable: false,
);

const _fields = <String, List<_Field>>{
  'categories': [
    _clientId,
    _Field(
      'name',
      _Kind.text,
      required: true,
      nullable: false,
      max: 200,
      fit: _Fit.clip,
    ),
    _Field('forItemType', _Kind.itemType, required: true, nullable: false),
    _Field('pos', _Kind.integer),
    _Field('hide', _Kind.boolean, nullable: false),
    _Field('shouldUpdate', _Kind.boolean, nullable: false),
    _updatedAt,
  ],
  'manga': [
    _clientId,
    _Field('source', _Kind.text, max: 200),
    _Field('sourceId', _Kind.integer),
    _Field('link', _Kind.text, max: _maxLink),
    _Field('localKey', _Kind.text, max: _maxLink, fit: _Fit.omit),
    _itemType,
    _Field('name', _Kind.text, max: 500, fit: _Fit.clip),
    _Field('imageUrl', _Kind.text, max: _maxLink, fit: _Fit.drop),
    _Field('description', _Kind.text, max: 10000, fit: _Fit.clip),
    _Field('author', _Kind.text, max: 500, fit: _Fit.clip),
    _Field('artist', _Kind.text, max: 500, fit: _Fit.clip),
    _Field('status', _Kind.status, nullable: false),
    _Field('genre', _Kind.texts, nullable: false, max: 100, fit: _Fit.clip),
    _Field('lang', _Kind.text, max: 20),
    _Field('lastUpdate', _Kind.number),
    _Field('favorite', _Kind.boolean, nullable: false),
    _Field('dateAdded', _Kind.number),
    _Field('lastRead', _Kind.number),
    _Field('isLocalArchive', _Kind.boolean, nullable: false),
    _Field('customCoverFromTracker', _Kind.text, max: _maxLink, fit: _Fit.drop),
    _Field('releasePlan', _Kind.text, max: 500, fit: _Fit.omit),
    _Field('trackerIds', _Kind.text, max: 500, fit: _Fit.omit),
    _Field('seasons', _Kind.text, max: 8000, fit: _Fit.omit),
    _Field(
      'categoryClientIds',
      _Kind.clientIds,
      nullable: false,
      max: _maxCategoriesPerManga,
      fit: _Fit.clip,
    ),
    _updatedAt,
  ],
  'chapters': [
    _clientId,
    _mangaClientId,
    _Field('name', _Kind.text, max: 500, fit: _Fit.clip),
    _Field('url', _Kind.text, max: _maxLink),
    _Field('scanlator', _Kind.text, max: 200, fit: _Fit.clip),
    _Field('dateUpload', _Kind.number),
    _Field('isFiller', _Kind.boolean, nullable: false),
    _Field('thumbnailUrl', _Kind.text, max: _maxLink, fit: _Fit.drop),
    _Field('description', _Kind.text, max: 5000, fit: _Fit.clip),
    _Field('downloadSize', _Kind.integer),
    _Field('duration', _Kind.integer),
    _Field('isRead', _Kind.boolean, nullable: false),
    _Field('isBookmarked', _Kind.boolean, nullable: false),
    _Field('lastPageRead', _Kind.text, max: 50),
    _Field('position', _Kind.text, max: _maxPosition, fit: _Fit.omit),
    _Field('annotations', _Kind.text, max: _maxAnnotations, fit: _Fit.omit),
    _Field('number', _Kind.number),
    _Field('isExtra', _Kind.boolean, nullable: false),
    _Field('archivePath', _Kind.text, max: _maxLink, fit: _Fit.omit),
    _readOn,
    _updatedAt,
  ],
  'tracks': [
    _clientId,
    _mangaClientId,
    _Field('syncId', _Kind.integer),
    _Field('mediaId', _Kind.integer),
    _Field('libraryId', _Kind.integer),
    _Field('title', _Kind.text, max: 500, fit: _Fit.clip),
    _Field('lastChapterRead', _Kind.number),
    _Field('totalChapter', _Kind.integer),
    _Field('score', _Kind.number),
    _Field('status', _Kind.trackStatus, nullable: false),
    _Field('startedReadingDate', _Kind.number),
    _Field('finishedReadingDate', _Kind.number),
    _Field('trackingUrl', _Kind.webUrl, max: _maxLink, fit: _Fit.drop),
    _Field('unlisted', _Kind.boolean),
    _Field('season', _Kind.integer),
    _itemType,
    _updatedAt,
  ],
  'histories': [
    _clientId,
    _mangaClientId,
    _Field('chapterClientId', _Kind.clientId, required: true, nullable: false),
    _itemType,
    _Field('date', _Kind.number),
    _Field('readingTimeSeconds', _Kind.integer, nullable: false),
    _Field('offContinue', _Kind.boolean),
    _Field('offHistory', _Kind.boolean),
    _Field('again', _Kind.boolean),
    _readOn,
    _updatedAt,
  ],
  'updates': [
    _clientId,
    _mangaClientId,
    _Field('chapterName', _Kind.text, max: 500, fit: _Fit.clip),
    _Field('date', _Kind.number),
    _updatedAt,
  ],
  'words': [
    _clientId,
    _Field(
      'word',
      _Kind.text,
      required: true,
      nullable: false,
      max: 500,
      fit: _Fit.clip,
    ),
    _Field('base', _Kind.text, max: 500, fit: _Fit.clip),
    _Field('lang', _Kind.text, max: 35, fit: _Fit.clip),
    _Field('reading', _Kind.text, max: 500, fit: _Fit.clip),
    _Field('meaning', _Kind.text, max: 4000, fit: _Fit.clip),
    _Field('dictionary', _Kind.text, max: 50, fit: _Fit.drop),
    _Field('note', _Kind.text, max: 4000, fit: _Fit.clip),
    _Field('sentence', _Kind.text, max: 2000, fit: _Fit.clip),
    _Field('bookTitle', _Kind.text, max: 500, fit: _Fit.clip),
    _Field('source', _Kind.text, max: 200, fit: _Fit.drop),
    _Field('link', _Kind.text, max: _maxLink, fit: _Fit.drop),
    _Field('chapterUrl', _Kind.text, max: _maxLink, fit: _Fit.drop),
    _Field('archivePath', _Kind.text, max: _maxLink, fit: _Fit.drop),
    _Field('cfi', _Kind.text, max: _maxPosition, fit: _Fit.drop),
    _Field('createdAt', _Kind.number),
    _Field('due', _Kind.number),
    _Field('stability', _Kind.number),
    _Field('difficulty', _Kind.number),
    _Field('reviewedAt', _Kind.number),
    _Field('firstReviewedAt', _Kind.number),
    _Field('reviews', _Kind.integer),
    _Field('lapses', _Kind.integer),
    _Field('scheduledAt', _Kind.number),
    _Field('ankiSent', _Kind.text, max: 64, fit: _Fit.drop),
    _Field('ankiNote', _Kind.integer),
    _updatedAt,
  ],
  'picks': [
    _clientId,
    _mangaClientId,
    _Field('data', _Kind.text, required: true, nullable: false, max: _maxPicks),
    _updatedAt,
  ],
  'readingDays': [
    _clientId,
    _Field('day', _Kind.integer, required: true, nullable: false),
    _itemType,
    _Field('name', _Kind.text, max: 500, fit: _Fit.clip),
    _Field('source', _Kind.text, max: 200, fit: _Fit.drop),
    _Field('link', _Kind.text, max: _maxLink, fit: _Fit.drop),
    _Field('lang', _Kind.text, max: 20, fit: _Fit.drop),
    _Field('audio', _Kind.boolean, nullable: false),
    _Field('seconds', _Kind.integer, nullable: false),
    _Field('characters', _Kind.integer, nullable: false),
    _Field('words', _Kind.integer, nullable: false),
    _Field(
      'episodes',
      _Kind.texts,
      nullable: false,
      max: _maxLink,
      fit: _Fit.clip,
    ),
    _updatedAt,
  ],
};

class ValidSyncRequest {
  ValidSyncRequest({
    required this.since,
    required this.cursors,
    required this.rows,
    required this.deleted,
    required this.settings,
  });

  final int since;
  final Map<String, String?> cursors;

  final Map<String, List<Map<String, dynamic>>> rows;
  final Map<String, List<int>> deleted;

  final Map<String, dynamic>? settings;
}

ValidSyncRequest validateSyncRequest(Object? raw) {
  final json = _object(raw);
  if (json == null) throw SyncRequestInvalid('the request is not an object');

  final since = json['since'];
  if (since != null && (since is! int || since < 0)) {
    throw SyncRequestInvalid('since');
  }

  final sessionToken = json['sessionToken'];
  if (sessionToken != null &&
      (sessionToken is! String || sessionToken.length > 500)) {
    throw SyncRequestInvalid('sessionToken');
  }

  final cursors = <String, String?>{};
  final rawCursors = json['cursors'];
  if (rawCursors != null) {
    if (rawCursors is! Map) throw SyncRequestInvalid('cursors');
    for (final MapEntry(:key, :value) in rawCursors.entries) {
      if (value != null && value is! String) {
        throw SyncRequestInvalid('cursors.$key');
      }
      cursors[key as String] = value as String?;
    }
  }

  final rows = <String, List<Map<String, dynamic>>>{};
  for (final entity in syncEntities) {
    final list = json[entity];
    if (list == null) {
      rows[entity] = const [];
      continue;
    }
    if (list is! List || list.length > maxRowsPerEntity) {
      throw SyncRequestInvalid(entity);
    }
    rows[entity] = [
      for (var i = 0; i < list.length; i++)
        _row(list[i], _fields[entity]!, '$entity[$i]'),
    ];
  }

  final deleted = <String, List<int>>{};
  final rawDeleted = json['deleted'];
  if (rawDeleted != null) {
    if (rawDeleted is! Map) throw SyncRequestInvalid('deleted');
    for (final entity in syncEntities) {
      final ids = rawDeleted[entity];
      if (ids == null) continue;
      if (ids is! List || ids.length > maxRowsPerEntity) {
        throw SyncRequestInvalid('deleted.$entity');
      }
      deleted[entity] = [
        for (final id in ids) _checkClientId(id, 'deleted.$entity'),
      ];
    }
  }

  Map<String, dynamic>? settings;
  final rawSettings = json['settings'];
  if (rawSettings != null) {
    final data = rawSettings is Map ? _object(rawSettings['data']) : null;
    final updatedAt = rawSettings is Map ? rawSettings['updatedAt'] : null;
    if (data == null ||
        updatedAt is! num ||
        !updatedAt.isFinite ||
        updatedAt.abs() > _maxSafeInteger ||
        jsonEncode(data).length > _maxSettingsLength) {
      throw SyncRequestInvalid('settings');
    }
    settings = {'data': data, 'updatedAt': updatedAt.toInt()};
  }

  return ValidSyncRequest(
    since: (since as int?) ?? 0,
    cursors: cursors,
    rows: rows,
    deleted: deleted,
    settings: settings,
  );
}

int _checkClientId(Object? value, String at) {
  if (value is int && value > 0 && value <= _maxSafeInteger) return value;
  throw SyncRequestInvalid(at);
}

Map<String, dynamic>? _object(Object? value) {
  if (value is! Map || value.keys.any((key) => key is! String)) return null;
  return value is Map<String, dynamic>
      ? value
      : Map<String, dynamic>.from(value);
}

Map<String, dynamic> _row(Object? value, List<_Field> fields, String at) {
  final raw = _object(value);
  if (raw == null) throw SyncRequestInvalid(at);
  final row = <String, dynamic>{};
  for (final field in fields) {
    final where = '$at.${field.name}';
    if (!raw.containsKey(field.name)) {
      if (field.required) throw SyncRequestInvalid(where);
      continue;
    }
    final value = raw[field.name];
    if (value == null) {
      if (!field.nullable) throw SyncRequestInvalid(where);
      row[field.name] = null;
      continue;
    }
    row[field.name] = _value(value, field, where);
  }
  return row;
}

Object _value(Object value, _Field field, String at) {
  final fits = field.fits;
  switch (field.kind) {
    case _Kind.clientId:
      return _checkClientId(value, at);
    case _Kind.integer:
      if (value is int && value.abs() <= _maxSafeInteger) return value;
    case _Kind.number:
      if (value is num && value.isFinite) {
        if (field.name != 'updatedAt') return value;
        if (value.abs() <= _maxSafeInteger) return value.toInt();
      }
    case _Kind.boolean:
      if (value is bool) return value;
    case _Kind.text:
      if (value is String && fits(value)) return value;
    case _Kind.webUrl:
      if (value is String && fits(value)) return value;
    case _Kind.itemType:
      if (wireItemTypes.contains(value)) return value;
    case _Kind.status:
      if (wireStatuses.contains(value)) return value;
    case _Kind.trackStatus:
      if (wireTrackStatuses.contains(value)) return value;
    case _Kind.texts:
      if (value is List &&
          value.length <= _maxGenres &&
          value.every((e) => e is String && fits(e))) {
        return List<String>.from(value);
      }
    case _Kind.clientIds:
      if (value is List && value.length <= field.max) {
        return [for (final id in value) _checkClientId(id, at)];
      }
  }
  throw SyncRequestInvalid(at);
}

({Map<String, dynamic>? row, String? tooLong}) fitSyncRow(
  String entity,
  Map<String, dynamic> row,
) {
  final fields = _fields[entity];
  if (fields == null) throw ArgumentError.value(entity, 'entity');
  Map<String, dynamic>? fitted;
  Map<String, dynamic> edit() => fitted ??= Map.of(row);
  for (final field in fields) {
    final value = row[field.name];
    switch ((field.kind, value)) {
      case (_Kind.text || _Kind.webUrl, final String text)
          when !field.fits(text):
        switch (field.fit) {
          case _Fit.refuse:
            return (row: null, tooLong: field.name);
          case _Fit.clip:
            edit()[field.name] = _clip(text, field.max);
          case _Fit.drop:
            edit()[field.name] = null;
          case _Fit.omit:
            edit().remove(field.name);
        }
      case (_Kind.texts, final List texts)
          when texts.length > _maxGenres ||
              texts.any((e) => e is String && e.length > field.max):
        edit()[field.name] = [
          for (final e in texts.take(_maxGenres))
            e is String ? _clip(e, field.max) : e,
        ];
      case (_Kind.clientIds, final List ids) when ids.length > field.max:
        edit()[field.name] = ids.sublist(0, field.max);
      default:
    }
  }
  return (row: fitted ?? row, tooLong: null);
}

String _clip(String text, int max) {
  if (text.length <= max) return text;
  var end = max;
  final last = text.codeUnitAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) end -= 1;
  return text.substring(0, end);
}
