import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:mangayomi/eval/aidoku/defaults.dart';
import 'package:mangayomi/eval/aidoku/engine.dart';
import 'package:mangayomi/eval/aidoku/filters.dart';
import 'package:mangayomi/eval/aidoku/log.dart';
import 'package:mangayomi/eval/aidoku/mapping.dart';
import 'package:mangayomi/eval/aidoku/net.dart';
import 'package:mangayomi/eval/aidoku/package.dart';
import 'package:mangayomi/eval/aidoku/preferences.dart';
import 'package:mangayomi/eval/aidoku/settings_store.dart';
import 'package:mangayomi/eval/interface.dart';
import 'package:mangayomi/eval/model/filter.dart' as m_filter;
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/eval/model/source_preference.dart';
import 'package:mangayomi/models/danmaku.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/services/http/image_download.dart';
import 'package:mangayomi/services/http/page_load_error.dart';
import 'package:mangayomi/services/source_code_errors.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/host_net.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/interpreter.dart';
import 'package:mangayomi/src/rust/aidoku_wasm/models.dart';
import 'package:mangayomi/src/rust/api/aidoku_wasm.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/localized_message.dart';

const _htmlEscape = HtmlEscape(HtmlEscapeMode.element);

class AidokuExtensionService implements ExtensionService, PictureSource {
  AidokuExtensionService(this.source);

  @override
  late Source source;

  late final _defaults = AidokuDefaults(source);
  late AidokuPackage _package = AidokuPackage(source);

  AidokuEngine? _engine;
  Future<AidokuEngine>? _start;

  List<AidokuFilter>? _filters;
  List<AidokuListing>? _listings;

  Future<void>? _lists;

  Future<AidokuEngine> _running() async {
    final start = _start ??= _startEngine();
    try {
      return await start;
    } catch (_) {
      if (identical(_start, start)) _start = null;
      rethrow;
    }
  }

  Future<AidokuEngine> _startEngine() async {
    final key = _package.settingsKey;
    _defaults.restore(key, _package.settings);
    return _engine = await AidokuEngine.start(
      _package.wasm,
      settingsKey: key,
      answer: (request) => answerAidokuRequest(source, request),
      cookieHosts: _ownHosts,
      onDefaultSet: (name, value) => _defaults.keep(key, name, value),
    );
  }

  Iterable<String> _ownHosts() sync* {
    for (final url in [source.baseUrl, ..._package.urls, _chosenUrl]) {
      final host = Uri.tryParse(url ?? '')?.host.toLowerCase();
      if (host != null && host.isNotEmpty) yield host;
    }
  }

  String? get _chosenUrl =>
      SettingsStore.shared.object('${_package.settingsKey}.url')?.toString();

  Future<AidokuEngine> _withLists() async {
    final engine = await _running();
    await (_lists ??= _loadLists(engine));
    return engine;
  }

  Future<void> _loadLists(AidokuEngine engine) async {
    final AidokuPackage(:filters, :listings) = _package;
    try {
      _filters ??= [
        ...filters,
        if (engine.features.dynamicFilters) ...await engine.getFilters(),
      ];
    } catch (e, st) {
      SourceCodeErrors.report(source, 'Filters', e, st);
    }
    try {
      _listings ??= [
        ...listings,
        if (engine.features.dynamicListings) ...await engine.getListings(),
      ];
    } catch (e, st) {
      SourceCodeErrors.report(source, 'Listings', e, st);
    }
    if (_filters == null || _listings == null) _lists = null;
  }

  Future<m_filter.FilterList> fetchFilterList() async {
    await _withLists();
    return getFilterList();
  }

  @override
  String get sourceBaseUrl =>
      (_engine == null ? null : _package.urls.firstOrNull) ??
      source.baseUrl ??
      '';

  @override
  bool get supportsLatest => switch (_listings) {
    final listings? => _latestListing(listings) != null,
    null => source.supportLatest ?? true,
  };

  @override
  void dispose() {
    _engine?.dispose();
    _engine = null;
    _start = null;
    _filters = null;
    _package = AidokuPackage(source);
    _lists = null;
    _listings = null;
  }

  @override
  Map<String, String> getHeaders() {
    final headers = <String, String>{};

    final activeUrl = _engine == null ? null : _chosenUrl;
    final baseUrl = (activeUrl != null && activeUrl.isNotEmpty)
        ? activeUrl
        : sourceBaseUrl;

    if (baseUrl.isNotEmpty) {
      headers['Referer'] = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
      try {
        final uri = Uri.parse(baseUrl);
        if (uri.hasScheme && uri.hasAuthority) {
          headers['Origin'] = '${uri.scheme}://${uri.host}';
        }
      } catch (_) {}
    }

    headers['Accept'] =
        'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8';

    return headers;
  }

  static final _latestName = RegExp(
    r'\b(latest|updates?|recent|newest|new)\b',
    caseSensitive: false,
  );

  static AidokuListing? _latestListing(List<AidokuListing> listings) {
    for (final l in listings) {
      if (l.id == 'latest' || _latestName.hasMatch(l.name)) return l;
    }
    return null;
  }

  @override
  Future<MPages> getPopular(int page) async {
    final engine = await _withLists();
    final listings = _listings ?? _package.listings;
    if (engine.features.providesListings && listings.isNotEmpty) {
      final popularListing = listings.firstWhere(
        (l) =>
            l.id == 'popular' ||
            l.name.toLowerCase().contains('popular') ||
            l.name.toLowerCase().contains('trending'),
        orElse: () => listings.first,
      );
      return aidokuPagesOf(await engine.getMangaList(popularListing, page));
    }
    return aidokuPagesOf(await engine.searchMangaList(null, page, const []));
  }

  @override
  Future<MPages> getLatestUpdates(int page) async {
    final engine = await _withLists();
    final latest = engine.features.providesListings
        ? _latestListing(_listings ?? _package.listings)
        : null;
    if (latest == null) return MPages(list: [], hasNextPage: false);
    return aidokuPagesOf(await engine.getMangaList(latest, page));
  }

  @override
  Future<MPages> search(String query, int page, List<dynamic> filters) async {
    final engine = await _withLists();
    final chosen = query.isNotEmpty && _package.hidesFiltersWhileSearching
        ? const <AidokuFilterValue>[]
        : aidokuValuesOf(filters, _filters ?? _package.filters);
    return aidokuPagesOf(await engine.searchMangaList(query, page, chosen));
  }

  @override
  Future<MManga> getDetail(String url) async {
    final engine = await _running();
    return aidokuMangaOf(
      await engine.getMangaUpdate(aidokuTitleOfLink(url)),
      url,
    );
  }

  @override
  Future<List<PageUrl>> getPageList(String url) async {
    final engine = await _running();
    final pages = await engine.getPageList(
      aidokuTitleOfLink(url),
      aidokuChapterOfLink(url),
    );
    final headers = getHeaders();
    final AidokuSourceFeatures(:providesImageRequests, :processesPages) =
        engine.features;
    PageUrl cannotShow(String kind) => throw localizedMessage(
      (l10n) => l10n.source_pages_not_pictures(source.name ?? '', kind),
    );
    return [
      for (final page in pages)
        switch (page) {
          AidokuPage_Url(:final url, :final context) => PageUrl(
            url,
            headers: {...headers},
            forSource: providesImageRequests || processesPages
                ? {for (final (name, value) in context) name: value}
                : null,
          ),
          AidokuPage_Image(:final data?) => PageUrl(
            'data:${imageMimeType(data)};base64,${base64Encode(data)}',
          ),
          AidokuPage_Image() => cannotShow('image'),
          AidokuPage_Text() => cannotShow('text'),
          AidokuPage_ZipFile() => cannotShow('zip'),
        },
    ];
  }

  @override
  Future<Uint8List> getPicture(PageUrl page, FetchPicture fetch) async {
    final engine = await _running();
    final AidokuSourceFeatures(:providesImageRequests, :processesPages) =
        engine.features;
    final context = page.forSource!;
    final asked = _AskedPicture(
      page.url,
      providesImageRequests
          ? await engine.getImageRequest(page.url, context)
          : null,
    );
    final Uint8List file;
    try {
      file = await asked.fetchWith(fetch);
    } on PageLoadError catch (error) {
      final status = error.status;
      if (!processesPages || status == null) rethrow;
      return engine
          .processPageImage(asked.answered(status, Uint8List(0)), context)
          .onError((_, _) => throw error);
    }
    return processesPages
        ? engine.processPageImage(asked.answered(200, file), context)
        : file;
  }

  @override
  Future<Uint8List> getCover(String url, FetchPicture fetch) async {
    final engine = await _orNull(_running);
    if (engine == null) return fetch(url);
    final AidokuSourceFeatures(:providesImageRequests, :processesCovers) =
        engine.features;
    final asked = _AskedPicture(
      url,
      providesImageRequests
          ? await _orNull(() => engine.getImageRequest(url, const {}))
          : null,
    );
    final file = await asked.fetchWith(fetch);
    if (!processesCovers) return file;
    return await _orNull(
          () => engine.processCoverImage(asked.answered(200, file)),
        ) ??
        file;
  }

  Future<T?> _orNull<T>(Future<T?> Function() ask) async {
    try {
      return await ask();
    } catch (e, st) {
      AidokuLog.error('Cover', '${source.name}: $e', null, st);
      return null;
    }
  }

  @override
  Future<List<Danmaku>> getDanmaku(String url) async => const [];

  @override
  Future<List<Video>> getVideoList(String url) async {
    return [];
  }

  @override
  Future<String> getHtmlContent(String name, String url) async {
    final engine = await _running();
    final pages = await engine.getPageList(
      aidokuTitleOfLink(url),
      aidokuChapterOfLink(url, title: name),
    );
    final buffer = StringBuffer();
    for (final AidokuPage_Text(field0: text)
        in pages.whereType<AidokuPage_Text>()) {
      if (text.contains('<p>') ||
          text.contains('<div>') ||
          text.contains('<article>')) {
        buffer.writeln(text);
        continue;
      }
      for (final line in text.split('\n').map((line) => line.trim())) {
        if (line.isNotEmpty) {
          buffer.writeln('<p>${_htmlEscape.convert(line)}</p>');
        }
      }
    }
    return buffer.toString();
  }

  @override
  Future<String> cleanHtmlContent(String html) async {
    return html;
  }

  @override
  m_filter.FilterList getFilterList() {
    if (_filters case final asked? when asked.isNotEmpty) {
      return appFiltersOf(asked);
    }
    if (source.filterList case final stored? when stored.isNotEmpty) {
      try {
        final filters = m_filter.FilterList.fromJson(jsonDecode(stored));
        if (filters.filters.isNotEmpty) return filters;
      } catch (_) {}
    }
    return appFiltersOf(_package.filters);
  }

  @override
  List<SourcePreference> getSourcePreferences() {
    try {
      final AidokuPackage(:settingsKey, :settings) = _package;
      if (_engine == null) _defaults.restore(settingsKey, settings);
      return aidokuPreferences(settings, settingsKey, source.id);
    } catch (e, st) {
      AidokuLog.error('Package', 'cannot read the settings', e, st);
      return [];
    }
  }
}

class _AskedPicture {
  const _AskedPicture(this._url, this._request);

  final String _url;
  final AidokuNetRequest? _request;

  Future<Uint8List> fetchWith(FetchPicture fetch) => fetch(
    _request?.url ?? _url,
    method: _request?.method ?? 'GET',
    headers: {
      for (final (name, value) in _request?.headers ?? <(String, String)>[])
        name: value,
    },
    body: _request?.body,
  );

  AidokuPicture answered(int status, Uint8List file) => AidokuPicture(
    statusCode: status,
    url: _request?.url ?? _url,
    headers: _request?.headers ?? const [],
    file: file,
  );
}
