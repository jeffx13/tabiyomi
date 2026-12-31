import 'dart:convert';

import 'package:http/http.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/proto/mihon_extension_store.pb.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/extension_index/index_bytes.dart';
import 'package:mangayomi/services/extension_index/listing.dart';

Future<ExtensionStoreFetchResult> parseProtobufStore(
  String indexUrl,
  List<int> bytes,
  Client client,
) async {
  final store = NetworkExtensionStore.fromBuffer(bytes);
  // Unrelated bytes can parse as an empty store
  if (!store.hasField(101) && store.extensionListUrl.isEmpty) {
    throw unrecognizedIndex(indexUrl);
  }
  final repoName = store.name.isNotEmpty ? store.name : 'Mihon Repo';
  final website = store.hasField(4) && store.contact.website.isNotEmpty
      ? store.contact.website
      : null;

  var sources = <Source>[];
  if (store.hasField(101) && store.extensionList.extensions.isNotEmpty) {
    sources = _convertProtobufExtensionsToSources(
      indexUrl,
      store.extensionList.extensions,
    );
  } else if (store.extensionListUrl.isNotEmpty) {
    final listUrl = Uri.parse(indexUrl)
        .resolve(store.extensionListUrl)
        .toString();
    final listBytes = await fetchIndexBytes(client, listUrl);
    sources = listBytes[0] == 0x7B
        ? _convertJsonExtensionsToSources(
            indexUrl,
            _extensionsOf(listUrl, listBytes),
          )
        : _convertProtobufExtensionsToSources(
            indexUrl,
            ExtensionStoreExtensionList.fromBuffer(listBytes).extensions,
          );
  }

  return ExtensionStoreFetchResult(
    name: repoName,
    website: website,
    indexUrl: indexUrl,
    sources: sources,
  );
}

List<dynamic> _extensionsOf(String url, List<int> bytes) {
  final json = jsonDecode(utf8.decode(bytes));
  if (json is Map && json['extensions'] is List) return json['extensions'];
  throw unrecognizedIndex(url);
}

Future<ExtensionStoreFetchResult> parseMihonJsonStore(
  String indexUrl,
  Map<String, dynamic> jsonMap,
  Client client,
) async {
  final meta = jsonMap['meta'] as Map<String, dynamic>?;
  final repoName =
      (meta?['name'] as String?) ??
      (jsonMap['name'] as String?) ??
      'Mihon Repo';
  final website =
      (meta?['website'] as String?) ??
      (jsonMap['contact']?['website'] as String?);

  List<dynamic> rawExtensions = [];

  if (jsonMap['extensionList']?['extensions'] is List) {
    rawExtensions = jsonMap['extensionList']['extensions'] as List;
  } else if (jsonMap['extensionListUrl'] is String &&
      (jsonMap['extensionListUrl'] as String).isNotEmpty) {
    final listUrl = Uri.parse(indexUrl)
        .resolve(jsonMap['extensionListUrl'] as String)
        .toString();
    rawExtensions = _extensionsOf(
      listUrl,
      await fetchIndexBytes(client, listUrl),
    );
  }

  return ExtensionStoreFetchResult(
    name: repoName,
    website: website,
    indexUrl: indexUrl,
    sources: _convertJsonExtensionsToSources(indexUrl, rawExtensions),
  );
}

List<Source> _convertProtobufExtensionsToSources(
  String indexUrl,
  List<ExtensionStoreItem> extensions,
) {
  final sources = <Source>[];
  final baseUri = Uri.parse(indexUrl);

  for (final ext in extensions) {
    final pkgName = ext.packageName;
    final apkUrl = ext.hasField(3) && ext.resources.apkUrl.isNotEmpty
        ? baseUri.resolve(ext.resources.apkUrl).toString()
        : '';
    final iconUrl = ext.hasField(3) && ext.resources.iconUrl.isNotEmpty
        ? baseUri.resolve(ext.resources.iconUrl).toString()
        : '';

    Source mihon(String name, String lang, String baseUrl) => extensionListing(
      SourceCodeLanguage.mihon,
      pkgName.startsWith('eu.kanade.tachiyomi.animeextension')
          ? ItemType.anime
          : ItemType.manga,
      name: name,
      lang: lang,
      version: ext.versionName,
      baseUrl: baseUrl,
      sourceCodeUrl: apkUrl,
      iconUrl: iconUrl,
      // 2 = MIXED, 3 = NSFW
      isNsfw: ext.contentWarning >= 2,
    );

    if (ext.sources.isEmpty) {
      sources.add(
        mihon(mihonSourceName(ext.name), mihonPackageLang(pkgName), '')
          ..id = 'mihon-$pkgName'.hashCode,
      );
    } else {
      for (final src in ext.sources) {
        sources.add(
          mihon(src.name, src.language, src.homeUrl)
            ..id = 'mihon-${src.id}'.hashCode,
        );
      }
    }
  }

  return sources;
}

List<Source> _convertJsonExtensionsToSources(
  String indexUrl,
  List<dynamic> rawExtensions,
) {
  final sources = <Source>[];
  final baseUri = Uri.parse(indexUrl);

  for (final e in rawExtensions) {
    if (e is! Map<String, dynamic>) continue;
    final pkgName =
        (e['packageName'] as String?) ?? (e['pkg'] as String?) ?? '';
    final versionName =
        (e['versionName'] as String?) ?? (e['version'] as String?) ?? '0.0.1';
    final contentWarning = e['contentWarning'];
    final isNsfw = contentWarning is int
        ? contentWarning >= 2
        : (e['nsfw'] == 1 || e['nsfw'] == true);

    final resources = e['resources'] as Map<String, dynamic>?;
    final rawApkUrl =
        (resources?['apkUrl'] as String?) ??
        (e['apk'] != null ? 'apk/${e['apk']}' : '');
    final rawIconUrl =
        (resources?['iconUrl'] as String?) ??
        (pkgName.isNotEmpty ? 'icon/$pkgName.png' : '');

    Source mihon(String name, String lang, String baseUrl) => extensionListing(
      SourceCodeLanguage.mihon,
      pkgName.startsWith('eu.kanade.tachiyomi.animeextension')
          ? ItemType.anime
          : ItemType.manga,
      name: name,
      lang: lang,
      version: versionName,
      baseUrl: baseUrl,
      sourceCodeUrl: rawApkUrl.isNotEmpty
          ? baseUri.resolve(rawApkUrl).toString()
          : '',
      iconUrl: rawIconUrl.isNotEmpty
          ? baseUri.resolve(rawIconUrl).toString()
          : '',
      isNsfw: isNsfw,
    );

    final srcList = e['sources'] as List?;
    if (srcList != null && srcList.isNotEmpty) {
      for (final srcJson in srcList) {
        if (srcJson is! Map<String, dynamic>) continue;
        sources.add(
          mihon(
            (srcJson['name'] as String?) ?? '',
            (srcJson['language'] as String?) ??
                (srcJson['lang'] as String?) ??
                'all',
            (srcJson['homeUrl'] as String?) ??
                (srcJson['baseUrl'] as String?) ??
                '',
          )..id = 'mihon-${srcJson['id']}'.hashCode,
        );
      }
    } else {
      sources.add(
        mihon(
          mihonSourceName((e['name'] as String?) ?? pkgName),
          (e['lang'] as String?) ?? mihonPackageLang(pkgName),
          (e['baseUrl'] as String?) ?? '',
        )..id = 'mihon-$pkgName'.hashCode,
      );
    }
  }

  return sources;
}
