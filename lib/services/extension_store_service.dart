import 'dart:convert';

import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/services/extension_index/aidoku_index.dart';
import 'package:mangayomi/services/extension_index/index_bytes.dart';
import 'package:mangayomi/services/extension_index/listing.dart';
import 'package:mangayomi/services/extension_index/mihon_index.dart';
import 'package:mangayomi/services/extension_index/source_list.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/logger.dart';

class ExtensionStoreService {
  /// Must throw, an empty index would withdraw every source
  static Future<ExtensionStoreFetchResult> fetchStore(
    String indexUrl,
    InterceptedClient client,
  ) => _read(indexUrl, client, follow: true);

  static Future<ExtensionStoreFetchResult> _read(
    String indexUrl,
    InterceptedClient client, {
    required bool follow,
  }) async {
    final bytes = await fetchIndexBytes(client, indexUrl);
    Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      json = null;
    }
    return switch (json) {
      final List<dynamic> list => _parseList(
        indexUrl,
        list,
        client,
        follow: follow,
      ),
      final Map<String, dynamic> map => _parseObject(
        indexUrl,
        map,
        client,
        follow: follow,
      ),
      _ => parseProtobufStore(indexUrl, bytes, client),
    };
  }

  static Future<ExtensionStoreFetchResult?> _followIndex(
    String url,
    InterceptedClient client,
  ) async {
    try {
      final result = await _read(url, client, follow: false);
      return result.sources.isEmpty ? null : result;
    } catch (error, stackTrace) {
      recordError(error, stack: stackTrace, source: 'extension_store_service');
      return null;
    }
  }

  static Future<ExtensionStoreFetchResult> _parseList(
    String indexUrl,
    List<dynamic> list,
    InterceptedClient client, {
    required bool follow,
  }) async {
    String? repoName;
    String? repoWebsite;
    final baseUrl =
        RegExp(r'^(.*)/[^/]+\.json$').firstMatch(indexUrl)?.group(1) ??
        indexUrl;
    try {
      final repoRes = await client
          .get(Uri.parse('$baseUrl/repo.json'))
          .timeout(const Duration(seconds: 60));
      if (repoRes.statusCode == 200) {
        final repoJson = jsonDecode(repoRes.body);
        if (repoJson is Map) {
          final indexV2 = repoJson['index_v2'];
          if (follow && indexV2 is String && indexV2.isNotEmpty) {
            final redirected = await _followIndex(indexV2, client);
            if (redirected != null) return redirected;
          }
          repoName = (repoJson['meta']?['name'] ?? repoJson['name']) as String?;
          repoWebsite =
              (repoJson['meta']?['website'] ?? repoJson['website']) as String?;
        }
      }
    } catch (e, st) {
      AppLogger.log(
        'fetchStore: repo.json check failed: $e\n$st',
        logLevel: LogLevel.error,
      );
    }
    return parseSourceList(
      indexUrl,
      list,
      name: repoName,
      website: repoWebsite,
    );
  }

  static Future<ExtensionStoreFetchResult> _parseObject(
    String indexUrl,
    Map<String, dynamic> jsonMap,
    InterceptedClient client, {
    required bool follow,
  }) async {
    final indexV2 = jsonMap['index_v2'];
    if (follow && indexV2 is String && indexV2.isNotEmpty) {
      final redirected = await _followIndex(indexV2, client);
      if (redirected != null) return redirected;
    }

    if (jsonMap['sources'] is List) {
      final aidokuResult = parseAidokuIndex(indexUrl, jsonMap);
      if (aidokuResult.sources.isNotEmpty) return aidokuResult;
    } else if (jsonMap['extensionList'] is! Map &&
        jsonMap['extensionListUrl'] is! String) {
      throw unrecognizedIndex(indexUrl);
    }
    return parseMihonJsonStore(indexUrl, jsonMap, client);
  }
}
