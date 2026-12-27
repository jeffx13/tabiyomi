import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'interpreter/runner.dart';
import 'models/chapter.dart';
import 'models/filter.dart';
import 'models/filter_value.dart';
import 'models/listing.dart';
import 'models/manga.dart';
import 'models/page.dart';
import 'models/response.dart';
import 'models/setting.dart';
import 'models/source_features.dart';
import 'models/source_info.dart';
import 'store/settings_store.dart';
import 'util/logger.dart';

class Source {
  Source({
    required this.key,
    required this.name,
    required this.version,
    this.languages = const [],
    this.urls = const [],
    this.contentRating = SourceContentRating.safe,
    this.config,
    this.staticListings = const [],
    this.staticFilters = const [],
    List<Setting> staticSettings = const [],
    String? defaultLanguage,
    required this.runner,
  }) : settingsKey = settingsNamespace(key, defaultLanguage),
       staticSettings = initSettings(
         config,
         languages,
         urls,
         staticSettings,
         settingsNamespace(key, defaultLanguage),
         defaultLanguage: defaultLanguage,
       );

  static String settingsNamespace(String id, String? language) =>
      language == null || language.isEmpty ? id : '$id.$language';

  final String key;
  final String settingsKey;
  final String name;
  final int version;
  final List<String> languages;
  final List<String> urls;
  final SourceContentRating contentRating;
  final SourceConfiguration? config;
  final List<Listing> staticListings;
  final List<Filter> staticFilters;
  final List<Setting> staticSettings;
  AidokuRunner runner;

  String get id => key;
  String get apiVersion => '0.7';
  SourceFeatures get features => runner.features;

  static Future<Source> loadFromAix(
    File aixFile, {
    required Future<AidokuRunner> Function(
      Uint8List wasmBytes,
      String sourceKey,
    )
    runnerFactory,
    String? defaultLanguage,
  }) async {
    final bytes = await aixFile.readAsBytes();
    return await loadFromAixBytes(
      bytes,
      runnerFactory: runnerFactory,
      defaultLanguage: defaultLanguage,
    );
  }

  static Future<Source> loadFromAixBytes(
    Uint8List aixBytes, {
    required Future<AidokuRunner> Function(
      Uint8List wasmBytes,
      String sourceKey,
    )
    runnerFactory,
    String? defaultLanguage,
  }) async {
    final archive = ZipDecoder().decodeBytes(aixBytes);

    ArchiveFile? findFile(String name) {
      for (final file in archive.files) {
        final filename = file.name.replaceAll('\\', '/');
        if (filename == name ||
            filename == 'Payload/$name' ||
            filename.endsWith('/$name')) {
          return file;
        }
      }
      return null;
    }

    final sourceJsonFile = findFile('source.json');
    if (sourceJsonFile == null) {
      AidokuLogger.error(
        'Source',
        'loadFromAixBytes: source.json not found in archive',
      );
      throw const FormatException(
        'Invalid .aix archive: source.json not found',
      );
    }
    final sourceJsonStr = utf8.decode(sourceJsonFile.content as List<int>);
    final sourceJson = jsonDecode(sourceJsonStr) as Map<String, dynamic>;
    final sourceInfo = SourceInfo.fromJson(sourceJson);

    final wasmFile = findFile('main.wasm');
    if (wasmFile == null) {
      AidokuLogger.error(
        'Source',
        'loadFromAixBytes: main.wasm not found in archive',
      );
      throw const FormatException('Invalid .aix archive: main.wasm not found');
    }
    final wasmBytes = Uint8List.fromList(wasmFile.content as List<int>);

    final runner = await runnerFactory(
      wasmBytes,
      settingsNamespace(sourceInfo.info.id, defaultLanguage),
    );

    final filtersFile = findFile('filters.json');
    List<Filter> staticFilters = [];
    if (filtersFile != null) {
      try {
        final filtersJsonStr = utf8.decode(filtersFile.content as List<int>);
        final filtersJson = jsonDecode(filtersJsonStr);
        if (filtersJson is List) {
          staticFilters = filtersJson
              .map((e) => Filter.fromJson(e as Map<String, dynamic>))
              .toList();
        }
      } catch (e, st) {
        AidokuLogger.error(
          'Source',
          'loadFromAixBytes: error decoding filters.json',
          e,
          st,
        );
      }
    }

    final settingsFile = findFile('settings.json');
    List<Setting> staticSettings = [];
    if (settingsFile != null) {
      try {
        final settingsJsonStr = utf8.decode(settingsFile.content as List<int>);
        final settingsJson = jsonDecode(settingsJsonStr);
        if (settingsJson is List) {
          staticSettings = settingsJson
              .map((e) => Setting.fromJson(e as Map<String, dynamic>))
              .toList();
        }
      } catch (e, st) {
        AidokuLogger.error(
          'Source',
          'loadFromAixBytes: error decoding settings.json',
          e,
          st,
        );
      }
    }

    final allUrls = <String>[];
    if (sourceInfo.info.url != null) allUrls.add(sourceInfo.info.url!);
    if (sourceInfo.info.urls != null) allUrls.addAll(sourceInfo.info.urls!);

    return Source(
      key: sourceInfo.info.id,
      name: sourceInfo.info.name,
      version: sourceInfo.info.version,
      languages: sourceInfo.info.languages,
      urls: allUrls,
      contentRating: sourceInfo.info.contentRating ?? SourceContentRating.safe,
      config: sourceInfo.config,
      staticListings: sourceInfo.listings ?? [],
      staticFilters: staticFilters,
      staticSettings: staticSettings,
      defaultLanguage: defaultLanguage,
      runner: runner,
    );
  }

  static List<Setting> initSettings(
    SourceConfiguration? config,
    List<String> languages,
    List<String> urls,
    List<Setting> baseSettings,
    String key, {
    String? defaultLanguage,
  }) {
    final extra = <Setting>[];
    if (languages.length > 1) {
      final isSingle = config?.languageSelectType == LanguageSelectType.single;

      List<String> defaultLanguages;
      String defaultSingleLang = languages.first;

      if (defaultLanguage != null &&
          defaultLanguage.isNotEmpty &&
          defaultLanguage.toLowerCase() != 'all' &&
          defaultLanguage.toLowerCase() != 'multi') {
        final exact = languages
            .where((l) => l.toLowerCase() == defaultLanguage.toLowerCase())
            .toList();
        if (exact.isNotEmpty) {
          defaultLanguages = [exact.first];
          defaultSingleLang = exact.first;
        } else {
          final prefix = languages
              .where(
                (l) =>
                    l.toLowerCase().startsWith(defaultLanguage.toLowerCase()),
              )
              .toList();
          if (prefix.isNotEmpty) {
            defaultLanguages = prefix;
            defaultSingleLang = prefix.first;
          } else {
            defaultLanguages = languages;
          }
        }
      } else {
        defaultLanguages = languages;
      }

      final setting = Setting(
        key: isSingle ? 'language' : 'languages',
        title: isSingle ? 'LANGUAGE' : 'LANGUAGES',
        value: isSingle
            ? SelectSetting(values: languages, defaultValue: defaultSingleLang)
            : MultiSelectSetting(
                values: languages,
                defaultValue: defaultLanguages,
              ),
      );
      extra.add(
        Setting(
          title: setting.title,
          value: GroupSetting(items: [setting]),
        ),
      );
    }

    if (config?.allowsBaseUrlSelect == true && urls.length > 1) {
      final setting = Setting(
        key: 'url',
        title: 'BASE_URL',
        value: SelectSetting(values: urls, defaultValue: urls.first),
      );
      extra.add(
        Setting(
          title: setting.title,
          value: GroupSetting(items: [setting]),
        ),
      );
    }

    final all = [...extra, ...baseSettings];
    _loadDefaults(all, key);
    return all;
  }

  static void _loadDefaults(List<Setting> settings, String sourceKey) {
    void setIfNull(String? key, Object? val) {
      if (key == null || key.isEmpty || val == null) return;
      if (SettingsStore.shared.object('$sourceKey.$key') == null) {
        SettingsStore.shared.setValue('$sourceKey.$key', val);
      }
    }

    for (final s in settings) {
      final key = s.key;
      final v = s.value;
      if (v is GroupSetting) {
        _loadDefaults(v.items, sourceKey);
      } else if (v is PageSetting) {
        _loadDefaults(v.items, sourceKey);
      } else if (v is SelectSetting) {
        final def =
            v.defaultValue ?? (v.values.isNotEmpty ? v.values.first : null);
        if (def != null) {
          setIfNull(key, def);
        }
      } else if (v is MultiSelectSetting) {
        final def = v.defaultValue;
        if (def != null) {
          setIfNull(key, def);
        }
      } else if (v is ToggleSetting) {
        setIfNull(key, v.defaultValue);
      } else if (v is StepperSetting) {
        SettingsStore.shared.readWith('$sourceKey.$key', double.tryParse);
        setIfNull(key, v.defaultValue ?? v.minimumValue);
      } else if (v is SegmentSetting) {
        SettingsStore.shared.readWith('$sourceKey.$key', int.tryParse);
        setIfNull(key, v.defaultValue ?? 0);
      } else if (v is TextSetting) {
        if (v.defaultValue != null) {
          setIfNull(key, v.defaultValue);
        }
      } else if (v is EditableListSetting) {
        SettingsStore.shared.readWith(
          '$sourceKey.$key',
          (text) => [
            for (final entry in text.split(','))
              if (entry.trim() case final entry when entry.isNotEmpty) entry,
          ],
        );
        setIfNull(key, v.defaultValue);
      } else if (v is PickerSetting) {
        final def =
            v.defaultValue ?? (v.values.isNotEmpty ? v.values.first : null);
        if (def != null) {
          setIfNull(key, def);
        }
      }
    }
  }

  Future<MangaPageResult> getSearchMangaList(
    String? query,
    int page,
    List<FilterValue> filters,
  ) async {
    final activeFilters =
        (query != null &&
            query.isNotEmpty &&
            (config?.hidesFiltersWhileSearching ?? false))
        ? <FilterValue>[]
        : filters;
    final result = await runner.getSearchMangaList(query, page, activeFilters);
    return result;
  }

  Future<Manga> getMangaUpdate(
    Manga manga, {
    bool needsDetails = false,
    bool needsChapters = false,
  }) async {
    final updated = await runner.getMangaUpdate(
      manga,
      needsDetails: needsDetails,
      needsChapters: needsChapters,
    );
    updated.sourceKey = key;
    return updated;
  }

  Future<List<Page>> getPageList(Manga manga, Chapter chapter) async {
    final pages = await runner.getPageList(manga, chapter);
    return pages;
  }

  Future<MangaPageResult> getMangaList(Listing listing, int page) async {
    final result = await runner.getMangaList(listing, page);
    return result;
  }

  Future<List<Listing>> getListings() async {
    if (features.dynamicListings) {
      final dynamicListings = await runner.getListings();
      final all = [...staticListings, ...dynamicListings];
      return all;
    }
    return staticListings;
  }

  Future<List<Filter>> getSearchFilters() async {
    if (features.dynamicFilters) {
      final dynamicFilters = await runner.getSearchFilters();
      final all = [...staticFilters, ...dynamicFilters];
      return all;
    }
    return staticFilters;
  }

  List<Setting> getSettingsSync() {
    return staticSettings;
  }

  List<Filter> getSearchFiltersSync() {
    return staticFilters;
  }

  Future<ImageRequestResult?> getImageRequest(
    String url, {
    PageContext? context,
  }) async {
    final result = await runner.getImageRequest(url, context: context);
    return result;
  }

  void dispose() {
    runner.dispose();
  }
}
