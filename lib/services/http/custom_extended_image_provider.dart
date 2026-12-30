// ignore_for_file: non_nullable_equals_parameter, depend_on_referenced_packages, implementation_imports
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui show Codec;

import 'package:extended_image_library/src/extended_image_provider.dart';
import 'package:extended_image_library/src/platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http_client_helper/http_client_helper.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/http/image_cache_eviction.dart';
import 'package:mangayomi/services/http/site_checks.dart';
import 'package:mangayomi/services/http/image_download.dart';
import 'package:mangayomi/services/http/page_load_error.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:mangayomi/utils/web_view.dart';
import 'package:path/path.dart';
import 'package:extended_image_library/src/network/extended_network_image_provider.dart'
    as image_provider;

class CustomExtendedNetworkImageProvider
    extends ImageProvider<image_provider.ExtendedNetworkImageProvider>
    with ExtendedImageProvider<image_provider.ExtendedNetworkImageProvider>
    implements image_provider.ExtendedNetworkImageProvider {
  static final Map<String, Future<Uint8List?>> _inFlightRequests = {};

  /// Stops rebuilds from retrying a dead host
  static final Map<String, DateTime> _failedUntil = {};
  static const Duration _failureMemo = Duration(minutes: 2);

  static String normalizeCacheUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri != null &&
        (uri.host == '127.0.0.1' ||
            uri.host == 'localhost' ||
            uri.host == '::1') &&
        uri.path.startsWith('/image/')) {
      return 'http://127.0.0.1${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
    }
    return rawUrl;
  }

  static Future<File?> findCachedFile(
    String url,
    String? imageCacheFolderName,
  ) async {
    final directory = await StorageProvider().getCacheDirectory(
      imageCacheFolderName,
    );
    final file = File(
      join(directory.path, keyToMd5(normalizeCacheUrl(url.trim()))),
    );
    return await file.exists() && await isValidImageCacheFile(file)
        ? file
        : null;
  }

  static Uint8List? tryDecodeDataUri(String url) {
    if (!url.startsWith('data:')) return null;
    try {
      final commaIndex = url.indexOf(',');
      if (commaIndex != -1) {
        final headerPart = url.substring(0, commaIndex);
        final dataPart = url.substring(commaIndex + 1);
        if (headerPart.contains(';base64')) {
          return base64Decode(dataPart.replaceAll(RegExp(r'\s+'), ''));
        } else {
          return Uint8List.fromList(utf8.encode(Uri.decodeComponent(dataPart)));
        }
      }
    } catch (_) {}
    return null;
  }

  CustomExtendedNetworkImageProvider(
    this.url, {
    this.scale = 1.0,
    this.headers,
    this.cache = true,
    this.retries = 3,
    this.timeLimit,
    this.stallLimit,
    this.timeRetry = const Duration(milliseconds: 100),
    this.cacheKey,
    this.printError = true,
    this.cacheRawData = false,
    this.cancelToken,
    this.imageCacheName,
    this.imageCacheFolderName,
    this.cacheMaxAge = const Duration(days: 30),
    this.showCloudFlareError = false,
    this.isPage = false,
    this.fromSource,
  });

  final Future<Uint8List> Function(FetchPicture fetch)? fromSource;

  final bool isPage;

  @override
  final String? imageCacheName;

  @override
  final bool cacheRawData;

  @override
  final Duration? timeLimit;

  final Duration? stallLimit;

  @override
  final int retries;

  @override
  final Duration timeRetry;

  @override
  final bool cache;

  @override
  final String url;

  @override
  final double scale;

  @override
  final Map<String, String>? headers;

  @override
  final CancellationToken? cancelToken;

  @override
  final String? cacheKey;

  @override
  final bool printError;

  @override
  final Duration? cacheMaxAge;

  final bool showCloudFlareError;

  final String? imageCacheFolderName;

  @override
  ImageStreamCompleter loadImage(
    image_provider.ExtendedNetworkImageProvider key,
    ImageDecoderCallback decode,
  ) {
    final StreamController<ImageChunkEvent> chunkEvents =
        StreamController<ImageChunkEvent>();

    return MultiFrameImageStreamCompleter(
      codec:
          _loadAsync(
            key as CustomExtendedNetworkImageProvider,
            chunkEvents,
            decode,
          ).catchError((Object error, StackTrace stack) {
            // Evict, or the image cache keeps the failure and never retries
            scheduleMicrotask(() => key.imageCache.evict(key));
            Error.throwWithStackTrace(error, stack);
          }),
      scale: key.scale,
      chunkEvents: chunkEvents.stream,
      debugLabel: key.url,
      informationCollector: () {
        return <DiagnosticsNode>[
          DiagnosticsProperty<ImageProvider>('Image provider', this),
          DiagnosticsProperty<image_provider.ExtendedNetworkImageProvider>(
            'Image key',
            key,
          ),
        ];
      },
    );
  }

  @override
  Future<CustomExtendedNetworkImageProvider> obtainKey(
    ImageConfiguration configuration,
  ) {
    return SynchronousFuture<CustomExtendedNetworkImageProvider>(this);
  }

  Future<void> dropBrokenFile() async {
    final file = await findCachedFile(url, imageCacheFolderName);
    if (file == null) return;
    try {
      final codec = await instantiateImageCodec(
        await file.readAsBytes(),
        PaintingBinding.instance.instantiateImageCodecWithSize,
      );
      (await codec.getNextFrame()).image.dispose();
      codec.dispose();
    } catch (_) {
      await _dropCacheFile(cacheKey ?? keyToMd5(normalizeCacheUrl(url)));
    }
  }

  void forgive() =>
      _failedUntil.remove(cacheKey ?? keyToMd5(normalizeCacheUrl(url)));

  Future<void> forget() async {
    final key = cacheKey ?? keyToMd5(normalizeCacheUrl(url));
    _failedUntil.remove(key);
    await _dropCacheFile(key);
    await evict();
  }

  Future<ui.Codec> _loadAsync(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent> chunkEvents,
    ImageDecoderCallback decode,
  ) async {
    assert(key == this);
    if (key.url.startsWith('data:')) {
      final dataUriBytes = tryDecodeDataUri(key.url);
      if (dataUriBytes != null) {
        try {
          return await instantiateImageCodec(dataUriBytes, decode);
        } catch (e) {
          return Future<ui.Codec>.error(
            StateError('Failed to load data URI $url: $e'),
          );
        }
      }
    }

    final String md5Key = cacheKey ?? keyToMd5(normalizeCacheUrl(key.url));
    final failedUntil = _failedUntil[md5Key];
    if (failedUntil != null) {
      if (DateTime.now().isBefore(failedUntil)) {
        return Future<ui.Codec>.error(
          StateError('Failed to load $url recently; not retried yet.'),
        );
      }
      _failedUntil.remove(md5Key);
    }
    ui.Codec? result;
    Object? lastError;
    if (cache) {
      try {
        final Uint8List? data = await _loadCache(key, chunkEvents, md5Key);
        if (data != null) {
          result = await instantiateImageCodec(data, decode);
        }
      } catch (e) {
        lastError = e;
        if (e is! PageLoadError) await _dropCacheFile(md5Key);
        if (kDebugMode) {
          print(e);
        }
      }
    }

    // Don't retry a failed download, a dead host takes twice as long
    if (result == null &&
        (!cache || lastError != null && lastError is! PageLoadError)) {
      try {
        final Uint8List? data = await _loadNetworkWithDeduplication(
          key,
          chunkEvents,
          md5Key,
        );
        if (data != null) {
          result = await instantiateImageCodec(data, decode);
          if (cache) await _storeCacheFile(md5Key, data);
        }
      } catch (e) {
        lastError = e;
        if (kDebugMode) {
          print(e);
        }
      }
    }

    if (result == null) {
      if (timeLimit != null) {
        _failedUntil[md5Key] = DateTime.now().add(_failureMemo);
      }
      if (lastError case final PageLoadError error) {
        if (error.check case final check? when !isPage && hasWebView) {
          siteChecks.metByPicture(check, () => _failedUntil.remove(md5Key));
        }
        return Future<ui.Codec>.error(error);
      }
      return Future<ui.Codec>.error(
        StateError(
          'Failed to load $url.${lastError != null ? ' Cause: $lastError' : ''}',
        ),
      );
    }

    return result;
  }

  Future<void> _dropCacheFile(String md5Key) async {
    try {
      final directory = await StorageProvider().createCacheDirectory(
        imageCacheFolderName,
      );
      await File(join(directory.path, md5Key)).delete();
    } catch (_) {}
  }

  Future<void> _storeCacheFile(String md5Key, Uint8List data) async {
    try {
      final directory = await StorageProvider().createCacheDirectory(
        imageCacheFolderName,
      );
      await writeImageCacheFile(File(join(directory.path, md5Key)), data);
    } catch (_) {}
  }

  Future<Uint8List?> _loadNetworkWithDeduplication(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent>? chunkEvents,
    String md5Key,
  ) async {
    final existingRequest = _inFlightRequests[md5Key];
    if (existingRequest != null) {
      return await existingRequest;
    }

    final future = _loadNetwork(key, chunkEvents);
    _inFlightRequests[md5Key] = future;
    try {
      return await future;
    } finally {
      unawaited(_inFlightRequests.remove(md5Key));
    }
  }

  Future<Uint8List?> _loadCache(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent>? chunkEvents,
    String md5Key,
  ) async {
    final Directory cacheImagesDirectory = await StorageProvider()
        .createCacheDirectory(imageCacheFolderName);
    final cacheFile = File(join(cacheImagesDirectory.path, md5Key));

    Uint8List? kept;
    if (await cacheFile.exists()) {
      final bytes = await cacheFile.readAsBytes();
      if (bytes.isNotEmpty) kept = bytes;
      final now = DateTime.now();
      final age = now.difference(await cacheFile.lastModified());
      if (kept != null &&
          (key.cacheMaxAge == null || age <= key.cacheMaxAge!)) {
        unawaited(cacheFile.setLastModified(now).catchError((_) {}));
        return kept;
      }
    }

    final existingRequest = _inFlightRequests[md5Key];
    if (existingRequest != null) return await existingRequest;

    final future = _loadNetwork(key, chunkEvents).then(
      (data) => data ?? kept,
      onError: (Object error, StackTrace stack) =>
          kept ?? Error.throwWithStackTrace(error, stack),
    );
    _inFlightRequests[md5Key] = future;

    try {
      final data = await future;
      if (data != null && !identical(data, kept)) {
        try {
          await writeImageCacheFile(cacheFile, data);
          ImageCacheEviction.evictOldestIfNeededThrottled(cacheImagesDirectory);
        } catch (_) {}
      }
      return data;
    } finally {
      unawaited(_inFlightRequests.remove(md5Key));
    }
  }

  Future<Uint8List?> _loadNetwork(
    CustomExtendedNetworkImageProvider key,
    StreamController<ImageChunkEvent>? chunkEvents,
  ) async {
    Future<Uint8List?> fetch(
      String url, {
      String method = 'GET',
      Map<String, String> headers = const {},
      Uint8List? body,
    }) async {
      if (url.startsWith('data:')) return tryDecodeDataUri(url);
      return ImageDownload(
        url: url,
        method: method,
        body: body,
        isPage: isPage,
        headers: {...?this.headers, ...headers},
        retries: retries,
        timeRetry: timeRetry,
        timeLimit: timeLimit,
        stallLimit: stallLimit,
        cancelToken: cancelToken,
        showCloudFlareError: showCloudFlareError,
      ).run(chunkEvents);
    }

    final fromSource = this.fromSource;
    if (fromSource == null) return fetch(key.url);
    try {
      return await fromSource(
        (url, {method = 'GET', headers = const {}, body}) async =>
            await fetch(url, method: method, headers: headers, body: body) ??
            (throw StateError('No picture at $url')),
      );
    } catch (error, stack) {
      Error.throwWithStackTrace(PageLoadError.from(error), stack);
    }
  }

  @override
  bool operator ==(dynamic other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is CustomExtendedNetworkImageProvider &&
        url == other.url &&
        scale == other.scale &&
        cacheRawData == other.cacheRawData &&
        timeLimit == other.timeLimit &&
        stallLimit == other.stallLimit &&
        cancelToken == other.cancelToken &&
        timeRetry == other.timeRetry &&
        cache == other.cache &&
        cacheKey == other.cacheKey &&
        isPage == other.isPage &&
        retries == other.retries &&
        imageCacheName == other.imageCacheName &&
        cacheMaxAge == other.cacheMaxAge;
  }

  @override
  int get hashCode => Object.hash(
    url,
    scale,
    cacheRawData,
    timeLimit,
    stallLimit,
    cancelToken,
    timeRetry,
    cache,
    cacheKey,
    isPage,
    retries,
    imageCacheName,
    cacheMaxAge,
  );

  @override
  String toString() => '$runtimeType("$url", scale: $scale)';

  @override
  Future<Uint8List?> getNetworkImageData({
    StreamController<ImageChunkEvent>? chunkEvents,
  }) async {
    if (url.startsWith('data:')) {
      return tryDecodeDataUri(url);
    }

    final String uId = cacheKey ?? keyToMd5(normalizeCacheUrl(url));

    if (cache) {
      return await _loadCache(this, chunkEvents, uId);
    }

    return await _loadNetworkWithDeduplication(this, chunkEvents, uId);
  }

  @override
  WebHtmlElementStrategy get webHtmlElementStrategy =>
      WebHtmlElementStrategy.fallback;
}
