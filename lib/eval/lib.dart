import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:mangayomi/eval/interface.dart';
import 'package:mangayomi/models/source.dart';

import 'dart/service.dart';
import 'javascript/service.dart';
import 'mihon/service.dart';
import 'lnreader/service.dart';
import 'aidoku/service.dart';

ExtensionService getExtensionService(Source source, String androidProxyServer) {
  return switch (source.sourceCodeLanguage) {
    SourceCodeLanguage.dart => DartExtensionService(source),
    SourceCodeLanguage.javascript => JsExtensionService(source),
    SourceCodeLanguage.mihon => MihonExtensionService(
      source,
      androidProxyServer,
    ),
    SourceCodeLanguage.lnreader => LNReaderExtensionService(source),
    SourceCodeLanguage.aidoku => AidokuExtensionService(source),
  };
}

/// Cached services are shared, don't dispose them
const _cachedServiceLimit = 6;
final _serviceCache = <String, ExtensionService>{};

@visibleForTesting
ExtensionService Function(Source source, String androidProxyServer)
createExtensionService = getExtensionService;

final _callsRunning = <ExtensionService, int>{};
final _evictedWhileRunning = <ExtensionService>{};

ExtensionService getCachedExtensionService(
  Source source,
  String androidProxyServer,
) {
  final proxy = source.sourceCodeLanguage == SourceCodeLanguage.mihon
      ? androidProxyServer
      : '';
  final key =
      '${source.id}|${source.version}|${source.sourceCode?.hashCode}|$proxy';
  final cached = _serviceCache.remove(key);
  if (cached != null) {
    _serviceCache[key] = cached;
    return cached;
  }
  final service = createExtensionService(source, androidProxyServer);
  _serviceCache[key] = service;
  if (_serviceCache.length > _cachedServiceLimit) {
    _evict(_serviceCache.keys.first);
  }
  return service;
}

void _evict(String key) {
  final evicted = _serviceCache.remove(key)!;
  if (_callsRunning.containsKey(evicted)) {
    _evictedWhileRunning.add(evicted);
  } else {
    evicted.dispose();
  }
}

void forgetExtensionService(int? sourceId) =>
    [..._serviceCache.keys.where((key) => key.startsWith('$sourceId|'))]
        .forEach(_evict);

Future<T> withExtensionService<T>(
  Source source,
  String proxyServer,
  Future<T> Function(ExtensionService service) action,
) async {
  final shared = source.sourceCodeLanguage == SourceCodeLanguage.aidoku;
  final service = shared
      ? getCachedExtensionService(source, proxyServer)
      : createExtensionService(source, proxyServer);
  if (shared) _callsRunning.update(service, (n) => n + 1, ifAbsent: () => 1);
  try {
    return await action(service);
  } finally {
    if (!shared) {
      service.dispose();
    } else if (_callsRunning.update(service, (n) => n - 1) == 0) {
      _callsRunning.remove(service);
      if (_evictedWhileRunning.remove(service)) service.dispose();
    }
  }
}
