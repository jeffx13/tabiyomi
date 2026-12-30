import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http_client_helper/http_client_helper.dart';
import 'package:mangayomi/services/download_manager/download_retry.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/page_load_error.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';

typedef FetchPicture = Future<Uint8List> Function(
  String url, {
  String method,
  Map<String, String> headers,
  Uint8List? body,
});

class ImageDownload {
  const ImageDownload({
    required this.url,
    required this.isPage,
    required this.headers,
    required this.retries,
    required this.timeRetry,
    required this.timeLimit,
    required this.stallLimit,
    required this.cancelToken,
    required this.showCloudFlareError,
    this.method = 'GET',
    this.body,
  });

  final String url;
  final String method;
  final Uint8List? body;
  final bool isPage;
  final Map<String, String>? headers;
  final int retries;
  final Duration timeRetry;
  final Duration? timeLimit;
  final Duration? stallLimit;
  final CancellationToken? cancelToken;
  final bool showCloudFlareError;

  static final Map<String, Future<void>> _hostPauses = {};

  static const _pageAttempts = 4;

  static const _pageRequestLimit = Duration(minutes: 10);

  Future<Uint8List?> run(StreamController<ImageChunkEvent>? chunkEvents) async {
    try {
      final Uri resolved = Uri.base.resolve(url);
      return await (isPage
          ? _fetchPage(resolved, chunkEvents)
          : _fetch(resolved, chunkEvents));
    } on OperationCanceledError catch (_) {
      if (kDebugMode) {
        print('User cancel request $url.');
      }
      return Future<Uint8List>.error(StateError('User cancel request $url.'));
    } catch (e) {
      if (isPage || e is PageLoadError && e.check != null) rethrow;
      if (kDebugMode) {
        print(e);
      }
    } finally {
      await chunkEvents?.close();
    }
    return null;
  }

  Future<Uint8List> _fetchPage(
    Uri resolved,
    StreamController<ImageChunkEvent>? chunkEvents,
  ) async {
    final cut = <int>{};
    for (var attempt = 1; ; attempt++) {
      await _hostPauses[resolved.host];
      try {
        return await _fetch(resolved, chunkEvents, cut);
      } on OperationCanceledError {
        rethrow;
      } catch (error) {
        final failure = error is PageLoadError
            ? error
            : PageLoadError(PageFailure.noConnection, cause: error);
        final wait = retryDelay(attempt, retryAfter: failure.retryAfter);
        if (failure.status == HttpStatus.tooManyRequests) {
          _pauseHost(resolved.host, wait);
        }
        final allowed = failure.reason == PageFailure.busy
            ? rateLimitedAttempts
            : _pageAttempts;
        if (!failure.retryable || attempt >= allowed) throw failure;
        await Future<void>.delayed(wait);
      }
    }
  }

  static void _pauseHost(String host, Duration wait) {
    late final Future<void> pause;
    pause = Future<void>.delayed(wait, () {
      if (identical(_hostPauses[host], pause)) _hostPauses.remove(host);
    });
    _hostPauses[host] = pause;
  }

  Future<Uint8List> _fetch(
    Uri resolved,
    StreamController<ImageChunkEvent>? chunkEvents, [
    Set<int>? cut,
  ]) async {
    final response = (await _tryGetResponse(resolved))!;
    if (response.statusCode != HttpStatus.ok) {
      unawaited(response.stream.listen(null).cancel());
      throw PageLoadError.response(response);
    }

    final int total = response.contentLength ?? 0;
    final BytesBuilder bytesBuilder = BytesBuilder(copy: false);
    int received = 0;

    final limit = timeLimit ?? stallLimit;
    await for (final chunk
        in limit == null ? response.stream : response.stream.timeout(limit)) {
      bytesBuilder.add(chunk);
      received += chunk.length;
      // A retry after a failed decode gets an already closed controller
      if (chunkEvents != null && !chunkEvents.isClosed) {
        chunkEvents.add(
          ImageChunkEvent(
            cumulativeBytesLoaded: received,
            expectedTotalBytes: total > 0 ? total : null,
          ),
        );
      }
    }

    // content-length counts the encoded bytes, not the decoded ones
    if (isPage &&
        received < total &&
        response.headers['content-encoding'] == null) {
      throw PageLoadError(
        PageFailure.noConnection,
        cause: 'cut off after $received of $total bytes',
      );
    }
    final Uint8List bytes = bytesBuilder.takeBytes();
    if (isPage && isNotPageImage(bytes)) {
      throw const PageLoadError(PageFailure.busy, cause: 'not a picture');
    }
    // Same short length twice means the server's file is like that
    if (cut != null && isCutPicture(bytes) && cut.add(bytes.length)) {
      throw PageLoadError(
        PageFailure.noConnection,
        cause: 'unfinished picture of ${bytes.length} bytes',
      );
    }
    if (bytes.isEmpty) {
      throw StateError('NetworkImage is an empty file: $resolved');
    }
    return bytes;
  }

  Future<StreamedResponse> _getResponse(Uri resolved) async {
    final optimizedHeaders = {
      ...?headers,
      'Accept-Encoding': 'gzip, deflate, br',
      'Accept': 'image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8',
      'Connection': 'keep-alive',
    };

    Request request() {
      final request = Request(method, resolved)
        ..headers.addAll(optimizedHeaders);
      if (body case final body?) request.bodyBytes = body;
      return request;
    }

    final limits = isPage ? {'timeout': _pageRequestLimit.inSeconds} : null;
    StreamedResponse response = await MClient.init(
      reqcopyWith: limits,
      showCloudFlareError: showCloudFlareError,
    ).send(request());

    // Only 403 and 503 point at the TLS fingerprint
    if (response.statusCode == HttpStatus.forbidden ||
        response.statusCode == HttpStatus.serviceUnavailable) {
      unawaited(response.stream.listen(null).cancel());
      final res = await MClient.init(
        reqcopyWith: {'useDartHttpClient': true, ...?limits},
        showCloudFlareError: showCloudFlareError,
      ).send(request());
      return res;
    }

    return response;
  }

  Future<StreamedResponse?> _tryGetResponse(Uri resolved) async {
    cancelToken?.throwIfCancellationRequested();

    int attempt = 0;
    final attempts = isPage ? 1 : retries;
    while (attempt < attempts) {
      try {
        final response = _getResponse(resolved);
        final limit = timeLimit ?? stallLimit;
        return await CancellationTokenSource.register(
          cancelToken,
          limit == null
              ? response
              : response.timeout(
                  limit,
                  onTimeout: () {
                    // A late response still needs its body cancelled
                    response
                        .then((late) => late.stream.listen(null).cancel())
                        .ignore();
                    throw TimeoutException('No answer', limit);
                  },
                ),
        );
      } catch (e) {
        attempt++;
        if (attempt >= attempts) {
          rethrow;
        }

        final backoffDelay = Duration(
          milliseconds: timeRetry.inMilliseconds * (1 << attempt),
        );

        if (kDebugMode) {
          print(
            'Retry attempt $attempt/$attempts after ${backoffDelay.inMilliseconds}ms',
          );
        }

        await Future.delayed(backoffDelay);
        cancelToken?.throwIfCancellationRequested();
      }
    }

    return null;
  }
}
