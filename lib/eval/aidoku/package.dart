import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:mangayomi/eval/aidoku/filters.dart';
import 'package:mangayomi/eval/aidoku/log.dart';
import 'package:mangayomi/eval/aidoku/setting.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/src/rust/api/aidoku_wasm.dart';

class AidokuPackage {
  AidokuPackage(this.source);
  final Source source;

  static String? settingsKeyOf(Source source) {
    try {
      return AidokuPackage(source).settingsKey;
    } catch (_) {
      return null;
    }
  }

  late final _aix = _read();

  Uint8List _read() {
    final code = source.sourceCode ?? '';
    final file = File(code.isNotEmpty ? code : source.sourceCodeUrl ?? '');
    if (file.existsSync()) return file.readAsBytesSync();
    try {
      if (code.isNotEmpty) return base64Decode(code);
    } on FormatException catch (_) {}
    throw StateError(
      'Aidoku source "${source.name}": its code is neither a file nor base64.',
    );
  }

  late final _source =
      _json('source.json') as Map<String, dynamic>? ??
      (throw const FormatException('The .aix has no source.json.'));
  late final _info = _source['info'] as Map<String, dynamic>? ?? _source;
  late final _config =
      _source['config'] as Map<String, dynamic>? ?? const <String, dynamic>{};

  Uint8List get wasm =>
      _file('main.wasm') ??
      (throw const FormatException('The .aix has no main.wasm.'));

  late final settingsKey = [
    _info['id'] as String? ?? '',
    if (source.lang case final lang? when lang.isNotEmpty) lang,
  ].join('.');

  late final List<String> urls = [
    ?_info['url'] as String?,
    ...?(_info['urls'] as List?)?.cast(),
  ];

  late final listings = [
    for (final Object? entry in _source['listings'] as List? ?? const [])
      switch (entry) {
        final Map<String, dynamic> listing => AidokuListing(
          id: listing['id'] as String? ?? '',
          name: listing['name'] as String? ?? '',
          isList: listing['kind'] == 1,
        ),
        _ => AidokuListing(id: '$entry', name: '$entry', isList: false),
      },
  ];

  bool get hidesFiltersWhileSearching =>
      _config['hidesFiltersWhileSearching'] == true;

  late final filters = _each('filters.json', aidokuFilterOf);

  late final settings = [
    ...?_languageSetting(),
    if (_config['allowsBaseUrlSelect'] == true && urls.length > 1)
      _group(
        'url',
        'BASE_URL',
        SelectSetting(values: urls, defaultValue: urls.first),
      ),
    ..._each('settings.json', AidokuSetting.fromJson),
  ];

  List<AidokuSetting>? _languageSetting() {
    final List<String> languages =
        (_info['languages'] as List?)?.cast() ?? const [];
    if (languages.length < 2) return null;
    final wanted = source.lang?.toLowerCase() ?? '';
    final exact = languages.where((l) => l.toLowerCase() == wanted).take(1);
    final alike = languages.where((l) => l.toLowerCase().startsWith(wanted));
    final chosen = [
      ...switch (wanted) {
        '' || 'all' || 'multi' => languages,
        _ when exact.isNotEmpty => exact,
        _ when alike.isNotEmpty => alike,
        _ => languages,
      },
    ];
    return [
      if (_config['languageSelectType'] == 'single')
        _group(
          'language',
          'LANGUAGE',
          SelectSetting(values: languages, defaultValue: chosen.first),
        )
      else
        _group(
          'languages',
          'LANGUAGES',
          MultiSelectSetting(values: languages, defaultValue: chosen),
        ),
    ];
  }

  static AidokuSetting _group(String key, String title, SettingKind kind) =>
      AidokuSetting(
        title: title,
        kind: GroupSetting([AidokuSetting(key: key, title: title, kind: kind)]),
      );

  List<T> _each<T>(String name, T Function(Map<String, dynamic>) read) {
    try {
      return readEach(_json(name), read);
    } catch (e, st) {
      AidokuLog.error('Package', 'cannot read $name', e, st);
      return const [];
    }
  }

  Object? _json(String name) => switch (_file(name)) {
    final bytes? => jsonDecode(utf8.decode(bytes)),
    null => null,
  };

  Uint8List? _file(String name) {
    for (final file in ZipDecoder().decodeBytes(_aix)) {
      final path = file.name.replaceAll('\\', '/');
      if (path == name || path.endsWith('/$name')) return file.content;
    }
    return null;
  }
}
