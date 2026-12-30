import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/download_manager/video_choice.dart'
    show isHlsUrl;
import 'package:mangayomi/services/download_manager/m3u8/m3u8_playlist.dart';
import 'package:mangayomi/services/download_manager/video_download.dart'
    show isWebPage;
import 'package:mangayomi/services/http/chunked_rc4.dart';
import 'package:mangayomi/services/http/hls_ads.dart';
import 'package:mangayomi/services/http/hls_playlist.dart';
import 'package:mangayomi/services/http/loopback_server.dart';
import 'package:mangayomi/services/http/m_client.dart';
import 'package:mangayomi/services/http/part_headers.dart';
import 'package:mangayomi/services/http/response_url.dart';
import 'package:mangayomi/services/http/stubborn_hosts.dart';
import 'package:mangayomi/services/local_books/readable_file.dart';

class HlsProxyService {
  HlsProxyService.at(this._address);

  static final HlsProxyService instance = HlsProxyService.at(
    InternetAddress.loopbackIPv4,
  );

  static const _maxSessions = 32;
  static const _sessionLifetime = Duration(hours: 4);
  static const _maxPlaylistBytes = 4 * 1024 * 1024;

  final InternetAddress _address;
  final _client = http.Client();

  http.Client get _upstream {
    final doh = MClient.dohProvider;
    return doh == null
        ? _client
        : MClient.httpClient(
            reqcopyWith: {'useDartHttpClient': true},
            dnsSettings: MClient.dnsOf(doh),
          );
  }

  final _random = Random.secure();
  final _sessions = <String, _HlsProxySession>{};
  HttpServer? _server;
  Future<HttpServer>? _startingServer;

  int? _port;

  static const _patience = Duration(seconds: 1);

  final _looked = <String, ({DateTime at, Future<bool> ads})>{};
  final _withAds = <String>{};

  final _through = <String>{};
  final _kinds = <String, Future<({ContentType? file, String? refused})>>{};

  bool goesThrough(String url) => _through.contains(Uri.tryParse(url)?.host);

  Future<({String? way, String? refused})> wayTo(
    String url,
    Map<String, String> headers,
  ) async {
    final key = '$url\n$headers', address = Uri.parse(url);
    try {
      final kind = await (_kinds[key] ??= _kindOf(address, headers));
      if (kind.refused == null) {
        if (address.host == _address.address && address.port == _port) {
          return (way: null, refused: null);
        }
        final way = await createUrl(url, headers, contentType: kind.file);
        _through.add(address.host);
        return (way: way, refused: null);
      }
      unawaited(_kinds.remove(key));
      return (way: null, refused: kind.refused);
    } catch (_) {
      unawaited(_kinds.remove(key));
      return (way: null, refused: null);
    }
  }

  Future<({ContentType? file, String? refused})> _kindOf(
    Uri url,
    Map<String, String> headers,
  ) async {
    const patience = Duration(seconds: 8);
    final request = http.Request('GET', url)
      ..headers.addAll(partHeaders(headers, url, video: url))
      ..headers[HttpHeaders.rangeHeader] = 'bytes=0-1023';
    final response = await _upstream.send(request).timeout(patience);
    final head = <int>[];
    // Breaking out hangs up on servers that ignore the range
    await for (final chunk in response.stream.timeout(patience)) {
      head.addAll(chunk);
      if (head.length >= 1024) break;
    }
    if (response.statusCode != 200 && response.statusCode != 206) {
      return (file: null, refused: 'HTTP ${response.statusCode}');
    }
    if (utf8.decode(head, allowMalformed: true).contains('#EXTM3U')) {
      return (file: null, refused: null);
    }
    if (isWebPage(head)) return (file: null, refused: 'HTML');
    if (isEncrypted(head)) return (file: null, refused: 'encrypted');
    return (
      file: ContentType.parse(
        response.headers[HttpHeaders.contentTypeHeader] ?? 'video/mp4',
      ),
      refused: null,
    );
  }

  bool looksForAds(String url) {
    if (!(settingsRepository.currentOrNull?.skipStreamAds ?? true)) {
      return false;
    }
    final uri = Uri.tryParse(url);
    return uri != null &&
        (uri.isScheme('http') || uri.isScheme('https')) &&
        uri.host != 'localhost' &&
        !uri.host.startsWith('127.') &&
        isHlsUrl(url);
  }

  bool foundAds(String url) => looksForAds(url) && _withAds.contains(url);

  Future<bool> hasAds(String url, Map<String, String>? headers) {
    final now = DateTime.now();
    _looked.removeWhere(
      (_, look) => now.difference(look.at) > const Duration(minutes: 10),
    );
    final key = '$url\n$headers';
    final look = _looked[key] ??= (
      at: now,
      ads: _look(Uri.parse(url), headers ?? const {}).then(
        (ads) {
          ads ? _withAds.add(url) : _withAds.remove(url);
          return ads;
        },
        onError: (Object _) {
          _looked.remove(key);
          return false;
        },
      ),
    );
    return look.ads.timeout(_patience, onTimeout: () => false);
  }

  Future<bool> _look(Uri url, Map<String, String> headers) async {
    Future<(Uri, String)> read(Uri address) async {
      final request = http.Request('GET', address);
      request.headers.addAll(partHeaders(headers, address, video: url));
      const patience = Duration(seconds: 6);
      final response = await _upstream.send(request).timeout(patience);
      if (response.statusCode != 200) throw StateError('No playlist');
      final bytes = await _readLimited(
        response.stream,
        _maxPlaylistBytes,
      ).timeout(patience);
      return (responseUrl(response), utf8.decode(bytes, allowMalformed: true));
    }

    var (base, body) = await read(url);
    var separate = false;
    if (m3u8Variants('$base', body).firstOrNull case final variant?) {
      separate = hasSeparateSound(body);
      (base, body) = await read(Uri.parse(variant.url));
    }
    return await _withoutAds(
          body,
          base,
          head: separate ? null : (segment) => _head(headers, url, segment),
        ) !=
        body;
  }

  final _cleaned = <(Uri, String), Future<String>>{};

  Future<String> _withoutAds(
    String body,
    Uri base, {
    required Future<List<int>?> Function(Uri segment)? head,
  }) {
    final cleaned = _cleaned[(base, body)] ??= withoutHlsAds(
      body,
      base,
      head: head,
    );
    if (_cleaned.length > 4) _cleaned.remove(_cleaned.keys.first);
    return cleaned;
  }

  Future<String> createUrl(
    String upstreamUrl,
    Map<String, String> headers, {
    ContentType? contentType,
    List<(String, String)> subtitles = const [],
    int? shownSubtitle,
    ChunkedRc4? cipher,
  }) async {
    final upstream = _validatedUpstream(upstreamUrl);
    final (server, token) = await _newSession(
      _HlsProxySession(
        Map.unmodifiable(headers),
        upstream,
        contentType: contentType,
        subtitles: subtitles,
        shownSubtitle: shownSubtitle,
        cipher: cipher,
      ),
    );
    return _buildUrl(
      server,
      token,
      upstream,
      cipher != null
          ? HlsProxyResourceType.audio
          : contentType == null
          ? HlsProxyResourceType.playlist
          : HlsProxyResourceType.fmp4,
    );
  }

  Future<String> createFileUrl(ReadableFile file, ContentType contentType) =>
      _createLocalUrl(
        // Some players go by the file extension
        'file.${switch (contentType.subType) {
          'mp2t' => 'ts',
          'x-matroska' => 'mkv',
          final other => other,
        }}',
        (request) => _sendFile(request, file, contentType),
      );

  Future<String> createTextUrl(
    String name,
    ContentType contentType,
    Future<String> Function() body,
  ) => _createLocalUrl(name, (request) async {
    final bytes = utf8.encode(await body());
    request.response
      ..headers.contentType = contentType
      ..contentLength = bytes.length;
    if (request.method != 'HEAD') request.response.add(bytes);
    await request.response.close();
  });

  Future<String> _createLocalUrl(
    String name,
    Future<void> Function(HttpRequest) serve,
  ) async {
    final (server, token) = await _newSession(
      _HlsProxySession(const {}, null, serve: serve),
    );
    return Uri(
      scheme: 'http',
      host: _address.address,
      port: server.port,
      pathSegments: [token, name],
    ).toString();
  }

  Future<(HttpServer, String)> _newSession(_HlsProxySession session) async {
    final server = await _ensureServer();
    _removeExpiredSessions();

    while (_address.isLoopback && _sessions.length >= _maxSessions) {
      _sessions.remove(_sessions.entries.first.key);
    }

    final token = _createToken();
    _sessions[token] = session;
    return (server, token);
  }

  bool _stopped = false;

  Future<void> stop() async {
    _stopped = true;
    _sessions.clear();
    final server = _server ?? await _startingServer;
    _server = null;
    _client.close();
    await server?.close(force: true);
  }

  static Future<void> _sendFile(
    HttpRequest request,
    ReadableFile file,
    ContentType contentType,
  ) async {
    final response = request.response;
    final length = await file.length();
    if (length == null) {
      response.statusCode = HttpStatus.notFound;
      return response.close();
    }
    var start = 0, end = length - 1;
    final range = RegExp(r'^bytes=(\d*)-(\d*)$')
        .firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '');
    if (range != null) {
      final from = int.tryParse(range[1]!), to = int.tryParse(range[2]!);
      if (from != null) {
        start = from;
        if (to != null && to < end) end = to;
      } else if (to != null) {
        start = max(0, length - to);
      }
      if (start > end) {
        response
          ..statusCode = HttpStatus.requestedRangeNotSatisfiable
          ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$length');
        return response.close();
      }
      response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$length',
        );
    }
    response
      ..headers.contentType = contentType
      ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..contentLength = end - start + 1;
    if (request.method != 'HEAD') {
      await response.addStream(file.openRead(start, end + 1));
    }
    await response.close();
  }

  Future<HttpServer> _ensureServer() =>
      _startingServer ??= _serving().whenComplete(() => _startingServer = null);

  Future<HttpServer> _serving() async {
    if (_server case final server?) {
      if (await stillServes(server)) return server;
      _server = null;
      try {
        await server.close(force: true);
      } catch (_) {}
    }
    try {
      return await _bindServer();
    } on SocketException {
      if (_port == null) rethrow;
      _port = null;
      return _bindServer();
    }
  }

  Future<void> keepServing() async {
    if (_server != null) await _ensureServer();
  }

  Future<HttpServer> _bindServer() async {
    if (_stopped) throw const SocketException.closed();
    final server = await HttpServer.bind(_address, _port ?? 0);
    if (_stopped) {
      await server.close(force: true);
      throw const SocketException.closed();
    }
    _server = server;
    _port = server.port;
    unawaited(
      server
          .forEach(_handleRequest)
          .catchError((Object _) {})
          .whenComplete(() => _ended(server)),
    );
    return server;
  }

  /// iOS can kill a suspended app's socket, rebind the same port
  Future<void> _ended(HttpServer server) async {
    if (!identical(_server, server)) return;
    _server = null;
    try {
      await _ensureServer();
    } on SocketException catch (_) {}
  }

  @visibleForTesting
  Future<void> debugCutOff({bool told = true}) async {
    final server = _server!;
    if (!told) {
      _server = await HttpServer.bind(_address, 0);
      await _server!.close(force: true);
    }
    await server.close(force: true);
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      // A TV's player is a web page on another origin, it needs CORS
      if (!_address.isLoopback) {
        request.response.headers
          ..set('access-control-allow-origin', '*')
          ..set('access-control-allow-headers', 'content-type, range')
          ..set(
            'access-control-expose-headers',
            'content-length, content-range, accept-ranges',
          );
        if (request.method == 'OPTIONS') {
          request.response.statusCode = HttpStatus.noContent;
          await request.response.close();
          return;
        }
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        request.response.statusCode = HttpStatus.methodNotAllowed;
        request.response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
        await request.response.close();
        return;
      }

      final segments = request.uri.pathSegments;
      final token = segments.isEmpty ? '' : segments.first;
      final session = _sessions[token];
      if (session == null || session.isExpired) {
        _sessions.remove(token);
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      session.touch();
      _sessions
        ..remove(token)
        ..[token] = session;
      if (session.serve case final serve?) return await serve(request);

      final encodedTarget = request.uri.queryParameters['url'];
      final upstream = encodedTarget != null
          ? _validatedUpstream(
              utf8.decode(base64Url.decode(base64Url.normalize(encodedTarget))),
            )
          : session.top?.scheme == 'data'
          ? session.top!
          : throw const FormatException('Missing URL');
      // LAN tokens can be sniffed, only serve URLs this proxy listed
      if (!_address.isLoopback &&
          !session.offered.contains(upstream.toString())) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      if (upstream.scheme == 'data') {
        final body = upstream.data!.contentAsString(encoding: utf8);
        await _sendPlaylist(request, session, token, upstream, upstream, body);
        return;
      }

      final upstreamRequest = http.Request(request.method, upstream);
      upstreamRequest.headers.addAll(
        partHeaders(session.headers, upstream, video: session.top!),
      );
      upstreamRequest.headers[HttpHeaders.acceptEncodingHeader] = 'identity';
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null) {
        upstreamRequest.headers[HttpHeaders.rangeHeader] = range;
      }

      final upstreamResponse = await sendInParts(_upstream, upstreamRequest);
      request.response.statusCode = upstreamResponse.statusCode;
      _copyHeaders(upstreamResponse.headers, request.response.headers);

      final name = segments.length >= 2 ? segments[1] : '';
      final isPlaylist = name.endsWith('.m3u8');
      final contentType =
          session.contentType ??
          (session.cipher == null
              ? _contentTypeForPath(name)
              : ContentType.parse(
                  upstreamResponse.headers[HttpHeaders.contentTypeHeader] ??
                      ContentType.binary.mimeType,
                ));
      if (request.method == 'HEAD') {
        request.response.headers.contentType = isPlaylist
            ? ContentType('application', 'vnd.apple.mpegurl', charset: 'utf-8')
            : contentType;
        if (!isPlaylist && upstreamResponse.contentLength != null) {
          request.response.contentLength = upstreamResponse.contentLength!;
        }
        await request.response.close();
        return;
      }

      if (isPlaylist &&
          upstreamResponse.statusCode >= 200 &&
          upstreamResponse.statusCode < 300) {
        final bytes = await _readLimited(
          upstreamResponse.stream,
          _maxPlaylistBytes,
        );
        await _sendPlaylist(
          request,
          session,
          token,
          upstream,
          responseUrl(upstreamResponse),
          utf8.decode(bytes, allowMalformed: true),
        );
        return;
      } else {
        request.response.headers.contentType = contentType;
        var length = upstreamResponse.contentLength;
        var body = upstreamResponse.stream as Stream<List<int>>;
        if (session.cipher case final cipher?
            when upstreamResponse.statusCode < 300) {
          final part = parseContentRange(
            upstreamResponse.headers[HttpHeaders.contentRangeHeader],
          );
          body = cipher.open(body, offset: part?.start ?? 0);
        }
        if (name == _fileNameFor(HlsProxyResourceType.transportStream) &&
            (range == null || range == 'bytes=0-')) {
          final int left;
          (body, left) = await withoutPicture(body);
          if (left > 0) {
            length = length == null ? null : length - left;
            request.response
              ..statusCode = HttpStatus.ok
              ..headers.removeAll(HttpHeaders.contentRangeHeader);
          }
        }
        if (length != null) request.response.contentLength = length;
        await request.response.addStream(body);
      }
      await request.response.close();
    } on FormatException {
      await _sendBadGateway(request.response);
    } on StateError {
      await _sendBadGateway(request.response);
    } on http.ClientException {
      await _sendBadGateway(request.response);
    } on SocketException {
      await _sendBadGateway(request.response);
    } catch (_) {
      await _sendBadGateway(request.response);
    }
  }

  Future<void> _sendPlaylist(
    HttpRequest request,
    _HlsProxySession session,
    String token,
    Uri upstream,
    Uri base,
    String body,
  ) async {
    if (hasSeparateSound(body)) session.separateSound = true;
    if ((settingsRepository.currentOrNull?.skipStreamAds ?? true) &&
        body.contains('#EXT-X-ENDLIST')) {
      body = await _withoutAds(
        body,
        base,
        head: session.separateSound
            ? null
            : (segment) => _head(session.headers, session.top!, segment),
      );
    }
    var rewritten = rewriteHlsPlaylist(
      body,
      base,
      (target, type) => _buildUrl(_server!, token, target, type),
    );
    if (session.subtitles.isNotEmpty &&
        upstream == session.top &&
        !request.uri.queryParameters.containsKey('inner')) {
      final self = Uri.parse(
        _buildUrl(_server!, token, upstream, HlsProxyResourceType.playlist),
      );
      rewritten = addHlsSubtitles(
        rewritten,
        '${self.replace(queryParameters: {...self.queryParameters, 'inner': '1'})}',
        session.subtitles,
        session.shownSubtitle,
      );
    }
    final output = utf8.encode(rewritten);
    request.response.headers
      ..removeAll(HttpHeaders.contentEncodingHeader)
      ..contentType = ContentType(
        'application',
        'vnd.apple.mpegurl',
        charset: 'utf-8',
      )
      ..contentLength = output.length;
    if (request.method != 'HEAD') request.response.add(output);
    await request.response.close();
  }

  Future<List<int>?> _head(
    Map<String, String> headers,
    Uri video,
    Uri segment,
  ) async {
    final request = http.Request('GET', segment);
    request.headers.addAll(partHeaders(headers, segment, video: video));
    return hlsSegmentHead(_upstream, request);
  }

  String _buildUrl(
    HttpServer server,
    String token,
    Uri upstream,
    HlsProxyResourceType type,
  ) {
    if (!_address.isLoopback) {
      _sessions[token]?.offered.add(upstream.toString());
    }
    final text = upstream.scheme == 'data' && upstream == _sessions[token]?.top;
    final encoded = base64UrlEncode(utf8.encode(upstream.toString()))
        .replaceAll('=', '');
    return Uri(
      scheme: 'http',
      host: _address.address,
      port: server.port,
      pathSegments: [token, _fileNameFor(type)],
      queryParameters: text ? null : {'url': encoded},
    ).toString();
  }

  Uri _validatedUpstream(String value) {
    final uri = Uri.parse(value);
    if (uri.scheme != 'data' &&
        (!uri.hasAuthority ||
            (uri.scheme != 'http' && uri.scheme != 'https'))) {
      throw const FormatException('Only HTTP(S) URLs can be proxied');
    }
    return uri;
  }

  String _createToken() {
    final bytes = Uint8List.fromList(
      List<int>.generate(32, (_) => _random.nextInt(256)),
    );
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  void _removeExpiredSessions() {
    _sessions.removeWhere((_, session) => session.isExpired);
  }

  static void _copyHeaders(
    Map<String, String> upstream,
    HttpHeaders downstream,
  ) {
    const skipped = {
      HttpHeaders.connectionHeader,
      HttpHeaders.contentEncodingHeader,
      HttpHeaders.contentLengthHeader,
      HttpHeaders.contentTypeHeader,
      'keep-alive',
      HttpHeaders.setCookieHeader,
      HttpHeaders.transferEncodingHeader,
    };
    for (final entry in upstream.entries) {
      if (!skipped.contains(entry.key.toLowerCase())) {
        downstream.set(entry.key, entry.value);
      }
    }
  }

  static Future<List<int>> _readLimited(
    Stream<List<int>> stream,
    int maximumBytes,
  ) async {
    final output = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (output.length + chunk.length > maximumBytes) {
        throw StateError('HLS playlist is too large');
      }
      output.add(chunk);
    }
    return output.takeBytes();
  }

  static Future<void> _sendBadGateway(HttpResponse response) async {
    try {
      response.statusCode = HttpStatus.badGateway;
      response.headers.contentType = ContentType.text;
      response.write('Unable to load the HLS resource');
    } on StateError catch (_) {}
    try {
      await response.close();
    } catch (_) {}
  }
}

class _HlsProxySession {
  _HlsProxySession(
    this.headers,
    this.top, {
    this.contentType,
    this.subtitles = const [],
    this.shownSubtitle,
    this.serve,
    this.cipher,
  }) : _lastUsed = DateTime.now();

  final Map<String, String> headers;
  final offered = <String>{};

  bool separateSound = false;

  final Uri? top;
  ContentType? contentType;
  final List<(String, String)> subtitles;
  final int? shownSubtitle;
  final Future<void> Function(HttpRequest)? serve;

  final ChunkedRc4? cipher;
  DateTime _lastUsed;

  bool get isExpired =>
      DateTime.now().difference(_lastUsed) > HlsProxyService._sessionLifetime;

  void touch() => _lastUsed = DateTime.now();
}

String _fileNameFor(HlsProxyResourceType type) => switch (type) {
  HlsProxyResourceType.playlist => 'playlist.m3u8',
  HlsProxyResourceType.fmp4 => 'segment.mp4',
  HlsProxyResourceType.transportStream => 'segment.ts',
  HlsProxyResourceType.subtitle => 'subtitle.vtt',
  HlsProxyResourceType.key => 'key.bin',
  HlsProxyResourceType.audio => 'audio',
};

ContentType _contentTypeForPath(String path) {
  if (path.endsWith('.m3u8')) {
    return ContentType('application', 'vnd.apple.mpegurl', charset: 'utf-8');
  }
  if (path.endsWith('.mp4')) return ContentType('video', 'mp4');
  if (path.endsWith('.ts')) return ContentType('video', 'mp2t');
  if (path.endsWith('.vtt')) {
    return ContentType('text', 'vtt', charset: 'utf-8');
  }
  return ContentType.binary;
}
