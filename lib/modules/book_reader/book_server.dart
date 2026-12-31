import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' show WebUri;
import 'package:mangayomi/modules/book_reader/book_fonts.dart';
import 'package:mangayomi/modules/book_reader/own_fonts.dart';
import 'package:mangayomi/services/http/loopback_server.dart';
import 'package:mangayomi/utils/downloaded_page_file.dart';
import 'package:path/path.dart' as p;

/// Token keeps others out. Loopback http is needed for modules and fonts
class BookServer {
  BookServer._(this._server, this._token) : _port = _server.port {
    _listen();
  }

  static BookServer? _instance;
  static Future<BookServer>? _starting;

  static Future<BookServer> get instance async {
    final server = _instance;
    if (server != null &&
        (await serves(server._server) || await server._bindAgain())) {
      return server;
    }
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  static Future<void> keepServing() async {
    if (_instance != null) await instance;
  }

  @visibleForTesting
  static Future<bool> Function(HttpServer server) serves = stillServes;

  HttpServer _server;
  final int _port; // Read once, a closed server's port may throw
  final String _token;
  final _books = <String, File>{};
  final _pictures = <String, Future<Uint8List?> Function(String url)>{};
  final _kept = <String, Set<String>>{};

  String get _base => 'http://127.0.0.1:$_port/$_token';

  WebUri page({required bool web}) =>
      WebUri('$_base/reader/index.html?app${web ? '&web' : ''}');

  String register(String id, File file) {
    _books[id] = file;
    return '$_base/book/$id/${Uri.encodeComponent(p.basename(file.path))}';
  }

  String registerPictures(
    String id,
    Future<Uint8List?> Function(String url) fetch,
  ) {
    _pictures[id] = fetch;
    return '$_base/picture/$id?u=';
  }

  String registerPicture(String id, File file) {
    (_kept[id] ??= {}).add(file.path);
    return '$_base/kept/$id?f=${Uri.encodeQueryComponent(file.path)}';
  }

  void unregister(String id) {
    _books.remove(id);
    _kept.remove(id);
    _pictures.remove(id);
  }

  static Future<BookServer> _start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final random = Random.secure();
    final token = List.generate(
      24,
      (_) => random.nextInt(36).toRadixString(36),
    ).join();
    return _instance = BookServer._(server, token);
  }

  /// iOS can reclaim the socket in the background: rebind the same port
  void _listen() {
    final server = _server;
    server.listen(
      (r) => unawaited(_handle(r)),
      onError: (Object _) {},
      onDone: () {
        if (identical(server, _server)) unawaited(_bindAgain());
      },
    );
  }

  Future<bool>? _binding;

  Future<bool> _bindAgain() =>
      _binding ??= _bind().whenComplete(() => _binding = null);

  Future<bool> _bind() async {
    try {
      await _server.close(force: true);
    } catch (_) {}
    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, _port);
      _listen();
      return true;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  Future<void> debugCutOff({bool portTaken = false}) async {
    final dead = _server;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    await dead.close(force: true);
    await _server.close(force: true);
    if (portTaken) await HttpServer.bind(InternetAddress.loopbackIPv4, _port);
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final path = request.uri.pathSegments;
      if (request.method != 'GET' || path.length < 3 || path[0] != _token) {
        response.statusCode = HttpStatus.notFound;
      } else if (path[1] == 'book') {
        final file = _books[path[2]];
        if (file == null) {
          response.statusCode = HttpStatus.notFound;
        } else {
          await _sendFile(response, file);
        }
      } else if (path[1] == 'picture') {
        final url = request.uri.queryParameters['u'] ?? '';
        final scheme = Uri.tryParse(url)?.scheme;
        final bytes = scheme == 'http' || scheme == 'https'
            ? await _pictures[path[2]]?.call(url)
            : null;
        if (bytes == null) {
          response.statusCode = HttpStatus.notFound;
        } else {
          response.headers.contentType = ContentType.parse(
            imageMimeType(bytes),
          );
          response.add(bytes);
        }
      } else if (path[1] == 'kept') {
        final file = request.uri.queryParameters['f'];
        if (file == null || _kept[path[2]]?.contains(file) != true) {
          response.statusCode = HttpStatus.notFound;
        } else {
          await _sendFile(response, File(file));
        }
      } else if (path[1] == 'reader' &&
          // Segments are decoded, so `..%2F` becomes `../` inside one
          !path.any((s) => s.contains('..') || s.contains(r'\'))) {
        final name = path.skip(2).join('/');
        final font = chineseFonts
            .where((f) => name == 'fonts/${f.id}')
            .firstOrNull
            ?.file;
        if (font != null) return await _sendFile(response, await font.file);
        if (name.startsWith('fonts/own/')) {
          final folder = await OwnFonts.folder();
          final file = File(p.join(folder.path, p.basename(name)));
          return await _sendFile(response, file);
        }
        final asset = name.startsWith('fonts/OpenDyslexic-')
            ? 'assets/fonts/OpenDyslexic/${p.basename(name)}'
            : 'assets/reader/$name';
        final data = await rootBundle.load(asset);
        response.headers
          ..contentType = _type(name)
          ..set(HttpHeaders.cacheControlHeader, 'max-age=86400, immutable');
        // CSP keeps remote images in a book from reporting it was opened
        if (name == 'index.html' &&
            !request.uri.queryParameters.containsKey('web')) {
          response.headers.set(
            'content-security-policy',
            "img-src 'self' blob: data:; media-src 'self' blob: data:",
          );
        }
        response.add(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      } else {
        response.statusCode = HttpStatus.notFound;
      }
    } catch (_) {
      try {
        response.statusCode = HttpStatus.notFound;
      } catch (_) {}
    } finally {
      try {
        await response.close();
      } catch (_) {}
    }
  }

  static Future<void> _sendFile(HttpResponse response, File file) async {
    response.headers
      ..contentType = _type(file.path)
      ..contentLength = await file.length()
      ..set(HttpHeaders.cacheControlHeader, 'no-store');
    await response.addStream(file.openRead());
  }

  static ContentType _type(String name) =>
      switch (p.extension(name).toLowerCase()) {
        '.html' => ContentType.html,
        '.js' => ContentType('text', 'javascript', charset: 'utf-8'),
        '.css' => ContentType('text', 'css', charset: 'utf-8'),
        '.woff2' => ContentType('font', 'woff2'),
        '.otf' => ContentType('font', 'otf'),
        '.ttf' => ContentType('font', 'ttf'),
        '.epub' => ContentType('application', 'epub+zip'),
        '.png' => ContentType('image', 'png'),
        '.jpg' || '.jpeg' => ContentType('image', 'jpeg'),
        '.webp' => ContentType('image', 'webp'),
        '.gif' => ContentType('image', 'gif'),
        '.avif' => ContentType('image', 'avif'),
        _ => ContentType.binary,
      };
}
