import 'dart:async';
import 'dart:io';

import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:path/path.dart' as path;

class AppLogger {
  static Future<Directory?> Function()? _folder;
  static File? _logFile;
  static IOSink? _sink;
  static bool _initialized = false;
  static bool _busy = false;
  static int _written = 0;

  static const _maxBytes = 1024 * 1024;

  static const _maxPending = 200;
  static final List<String> _pending = [];

  static Future<void> init(Future<Directory?> Function() folder) async {
    _folder = folder;
    if (_initialized || _busy) return;
    _busy = true;
    try {
      final enabled =
          (await settingsRepository.currentAsync)?.enableLogs ?? false;
      if (!enabled) {
        _pending.clear();
        return;
      }
      final directory = await folder();
      _logFile = File(path.join(directory!.path, 'logs.txt'));

      if (await _logFile!.exists() && await _logFile!.length() > _maxBytes) {
        await _logFile!.rename(_oldPath);
      }

      if (!await _logFile!.exists()) {
        await _logFile!.create(recursive: true);
      }

      _written = await _logFile!.length();
      _initialized = true;
      _goOn(_logFile!.openWrite(mode: FileMode.append));

      log('\n\nLogger initialized\n\n');
    } finally {
      _busy = false;
    }
  }

  static void log(String message, {LogLevel logLevel = LogLevel.info}) {
    final now = DateTime.now();
    final timestamp =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year.toString().padLeft(4, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

    final logMessage = '[$timestamp][${logLevel.toString()}] $message';
    if (!_initialized || _sink == null) {
      if (_pending.length >= _maxPending) _pending.removeAt(0);
      _pending.add(logMessage);
      return;
    }
    _sink!.writeln(logMessage);
    _written += logMessage.length + 1;
    if (_written > _maxBytes) _rotate();
  }

  static String get _oldPath =>
      path.join(_logFile!.parent.path, 'logs.old.txt');

  static Future<List<File>> files() async {
    if (_sink case final sink?) {
      _sink = null;
      try {
        await sink.flush();
      } finally {
        _initialized ? _goOn(sink) : await sink.close();
      }
    }
    final folder = (await _folder?.call())?.path;
    if (folder == null) return const [];
    return [
      for (final name in const ['logs.old.txt', 'logs.txt'])
        if (File(path.join(folder, name)) case final file
            when file.existsSync())
          file,
    ];
  }

  static void _goOn(IOSink sink) {
    _sink = sink;
    _pending
      ..forEach(sink.writeln)
      ..clear();
  }

  static void _rotate() {
    final old = _sink!;
    final file = _logFile!;
    final oldPath = _oldPath;
    _sink = null;
    unawaited(() async {
      try {
        await old.flush();
        await old.close();
        await file.rename(oldPath);
      } catch (_) {}
      if (!_initialized) return;
      _written = 0;
      _goOn(file.openWrite(mode: FileMode.append));
    }());
  }

  static Future<void> dispose() async {
    if (!_initialized || _busy) return;
    _busy = true;
    try {
      final sink = _sink;
      _sink = null;
      _initialized = false;
      await sink?.flush();
      await sink?.close();
      _logFile = null;
    } finally {
      _busy = false;
    }
  }
}

enum LogLevel {
  debug,
  info,
  warning,
  error;

  @override
  String toString() {
    switch (this) {
      case LogLevel.debug:
        return 'DEBUG';
      case LogLevel.info:
        return 'INFO';
      case LogLevel.warning:
        return 'WARNING';
      case LogLevel.error:
        return 'ERROR';
    }
  }
}
