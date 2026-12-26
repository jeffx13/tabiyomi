import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:url_launcher/url_launcher.dart';

class BrowserApp {
  const BrowserApp({required this.id, required this.name});

  final String id;

  final String name;
}

class ExternalBrowser {
  const ExternalBrowser._();

  static String get savedId =>
      settingsRepository.currentOrNull?.externalBrowser ?? '';

  static void save(String id) {
    settingsRepository.update((s) => s.externalBrowser = id);
  }

  static List<BrowserApp> available() => _cache ??= _listBrowsers();

  static void refreshAvailable() => _cache = null;

  static List<BrowserApp>? _cache;

  static List<BrowserApp> _listBrowsers() {
    if (Platform.isLinux) return _listBrowsersLinux();
    if (Platform.isMacOS) return _listBrowsersDefault();
    if (Platform.isWindows) return _listBrowsersDefault();
    return _listBrowsersDefault();
  }

  static List<BrowserApp> _listBrowsersDefault() => const [];

  static List<BrowserApp> _listBrowsersLinux() {
    final apps = <BrowserApp>[];
    final seen = <String>{};
    for (final dir in _applicationDirs()) {
      final directory = Directory(dir);
      if (!directory.existsSync()) continue;
      List<FileSystemEntity> entries;
      try {
        entries = directory.listSync();
      } catch (_) {
        continue;
      }
      for (final entity in entries) {
        if (entity is! File) continue;
        final basename = entity.uri.pathSegments.last;
        if (!basename.endsWith('.desktop') || seen.contains(basename)) continue;
        try {
          final entry = _parseDesktopFile(entity.readAsStringSync());
          if (!entry.isBrowser) continue;
          seen.add(basename);
          apps.add(BrowserApp(id: basename, name: entry.name));
        } catch (_) {
          continue;
        }
      }
    }
    apps.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return apps;
  }

  static Future<bool> open(String url) {
    if (Platform.isLinux) return _openLinux(url);
    if (Platform.isMacOS) return _openDefault(url);
    if (Platform.isWindows) return _openDefault(url);
    return _openDefault(url);
  }

  static Future<bool> _openLinux(String url) async {
    final uri = Uri.parse(url);
    final id = savedId;
    final isWeb = uri.scheme == 'http' || uri.scheme == 'https';
    if (id.isNotEmpty && isWeb && available().any((a) => a.id == id)) {
      try {
        final result = await Process.run(
          'gtk-launch',
          [id, url],
          // An AppImage's library paths break the browser
          environment: {'LD_LIBRARY_PATH': '', 'LD_PRELOAD': ''},
        );
        if (result.exitCode == 0) return true;
      } catch (_) {}
    }
    return _openDefault(url);
  }

  static Future<bool> _openDefault(String url) async {
    try {
      return await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      return false;
    }
  }

  static HttpServer? _oauthServer;
  static Timer? _oauthTimer;

  static Future<Uri?> openOAuth(
    String authUrl, {
    required int port,
    required String callbackUrlScheme,
  }) {
    if (Platform.isLinux) return _openOAuthLinux(authUrl, port: port);
    return _openOAuthDefault(authUrl, callbackUrlScheme: callbackUrlScheme);
  }

  static Future<Uri?> _openOAuthLinux(
    String authUrl, {
    required int port,
  }) async {
    // Close a pending login first: binding the port twice throws
    await _oauthServer?.close(force: true);
    _oauthServer = null;
    _oauthTimer?.cancel();
    HttpServer server;
    try {
      server = await HttpServer.bind('127.0.0.1', port);
      _oauthServer = server;
    } catch (_) {
      return null;
    }
    Uri? result;
    final timer = Timer(const Duration(minutes: 5), () {
      server.close(force: true);
    });
    _oauthTimer = timer;
    try {
      final opened = await open(authUrl);
      if (!opened) return null;
      await server.listen((request) async {
        request.response.headers.add('Content-Type', 'text/html');
        request.response.write(
          '<html><body>You can close this window and return to the app.</body></html>',
        );
        await request.response.close();
        result = request.requestedUri;
        await server.close(force: true);
      }).asFuture();
      return result;
    } catch (_) {
      return null;
    } finally {
      timer.cancel();
      if (identical(_oauthServer, server)) _oauthServer = null;
      if (identical(_oauthTimer, timer)) _oauthTimer = null;
      await server.close(force: true);
    }
  }

  static Future<Uri?> _openOAuthDefault(
    String authUrl, {
    required String callbackUrlScheme,
  }) => oAuthCallback(
    () => FlutterWebAuth2.authenticate(
      url: authUrl,
      callbackUrlScheme: callbackUrlScheme,
    ),
  );

  @visibleForTesting
  static Future<Uri?> oAuthCallback(
    Future<String> Function() authenticate,
  ) async {
    try {
      return Uri.parse(await authenticate());
    } on PlatformException catch (e) {
      if (e.code == 'CANCELED') return null;
      rethrow;
    }
  }

  /// snap and Flatpak exports aren't always in XDG_DATA_DIRS
  static List<String> _applicationDirs() {
    final home = Platform.environment['HOME'] ?? '';
    final dataHome =
        Platform.environment['XDG_DATA_HOME'] ?? '$home/.local/share';
    final dataDirs =
        Platform.environment['XDG_DATA_DIRS'] ?? '/usr/local/share:/usr/share';
    final dirs = <String>[];
    void add(String base) {
      if (base.isEmpty) return;
      final path = '$base/applications';
      if (!dirs.contains(path)) dirs.add(path);
    }

    add(dataHome);
    for (final base in dataDirs.split(':')) {
      add(base);
    }
    add('/var/lib/snapd/desktop');
    add('/var/lib/flatpak/exports/share');
    add('$home/.local/share/flatpak/exports/share');
    return dirs;
  }

  static _DesktopEntry _parseDesktopFile(String contents) {
    var isBrowser = false;
    var hidden = false;
    String? name;
    for (final rawLine in contents.split('\n')) {
      final line = rawLine.trim();
      if (line.startsWith('Name=') && name == null) {
        name = line.substring('Name='.length).trim();
      } else if (line.startsWith('Categories=')) {
        final categories = line.substring('Categories='.length).split(';');
        if (categories.contains('WebBrowser')) isBrowser = true;
      } else if (line.startsWith('NoDisplay=') || line.startsWith('Hidden=')) {
        final value = line.substring(line.indexOf('=') + 1).trim();
        if (value.toLowerCase() == 'true') hidden = true;
      }
    }
    return _DesktopEntry(isBrowser: isBrowser && !hidden, name: name ?? '');
  }
}

class _DesktopEntry {
  const _DesktopEntry({required this.isBrowser, required this.name});

  final bool isBrowser;
  final String name;
}
