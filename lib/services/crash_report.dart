import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:path/path.dart' as p;

@immutable
class CrashReport {
  const CrashReport({
    required this.time,
    required this.source,
    required this.error,
    this.stack,
    this.screen,
    this.occurrences = 1,
  });

  final DateTime time;

  final String source;

  final String error;

  final String? stack;

  final String? screen;

  final int occurrences;

  LikelyCause? get likelyCause => LikelyCause.of(error);

  String get summary {
    final line = error.split('\n').first.trim();
    return line.length <= 120 ? line : '${line.substring(0, 117)}...';
  }

  Map<String, dynamic> toJson() => {
    'time': time.toIso8601String(),
    'source': source,
    'error': error,
    if (stack != null) 'stack': stack,
    if (screen != null) 'screen': screen,
    if (occurrences > 1) 'occurrences': occurrences,
  };

  static CrashReport? fromJson(Map<String, dynamic> json) {
    final time = DateTime.tryParse(json['time'] as String? ?? '');
    final error = json['error'] as String?;
    if (time == null || error == null) return null;
    return CrashReport(
      time: time,
      source: json['source'] as String? ?? 'unknown',
      error: error,
      stack: json['stack'] as String?,
      screen: json['screen'] as String?,
      occurrences:
          (json['occurrences'] is int && (json['occurrences'] as int) > 0)
          ? json['occurrences'] as int
          : 1,
    );
  }
}

enum LikelyCause {
  browserCheck,
  network,
  timeout,
  certificate,
  nestedWrite,
  database,
  file,
  image,
  unsupported,
  assumption;

  static LikelyCause? of(String error) {
    final e = error.toLowerCase();
    bool says(List<String> words) => words.any(e.contains);
    if (says(const ['cloudflare', 'ddos-guard'])) return browserCheck;
    if (says(const [
      'socketexception',
      'failed host lookup',
      'connection closed',
      'connection refused',
    ])) {
      return network;
    }
    if (says(const ['timeoutexception', 'timed out'])) return timeout;
    if (says(const ['handshakeexception', 'certificate'])) return certificate;
    if (says(const ['isarerror'])) {
      return says(const ['transaction']) ? nestedWrite : database;
    }
    if (says(const ['filesystemexception', 'permission denied'])) return file;
    if (e.contains('failed to load') && e.contains('http')) return image;
    if (says(const ['unimplementederror'])) return unsupported;
    if (says(const ['rangeerror', 'null check operator'])) return assumption;
    return null;
  }

  String text(AppLocalizations l10n) => switch (this) {
    browserCheck => l10n.error_cause_browser_check,
    network => l10n.error_cause_network,
    timeout => l10n.error_cause_timeout,
    certificate => l10n.error_cause_certificate,
    database => l10n.error_cause_database,
    file => l10n.error_cause_file,
    image => l10n.error_cause_image,
    unsupported => l10n.error_cause_unsupported,
    nestedWrite || assumption => l10n.error_cause_app_bug,
  };
}

bool isExpectedFailure(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains('failed to load http') ||
      text.contains('failed to load data:image') ||
      text.contains('networkimageloadexception') ||
      text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('no such host is known') ||
      text.contains('name or service not known') ||
      text.contains('temporary failure in name resolution') ||
      text.contains('network is unreachable') ||
      text.contains('connection closed') ||
      text.contains('connection reset') ||
      text.contains('connection refused') ||
      text.contains('connection aborted') ||
      text.contains('broken pipe') ||
      text.contains('timeoutexception') ||
      text.contains('timed out') ||
      text.contains('synchostunreachable') ||
      text.contains('handshakeexception') ||
      text.contains('cloudflare') ||
      text.contains('ddos-guard') ||
      text.contains('could not decompress image') ||
      text.contains('invalid image data') ||
      text.contains('could not instantiate image codec') ||
      text.contains('imagecodecexception') ||
      text.contains('rhttpexception') ||
      RegExp(r'(?:http\s*)?status(?:\s*code)?\s*[:=]?\s*[45]\d\d')
          .hasMatch(text);
}

bool isExtensionFailure(Object error, {String? source, String? stack}) {
  final text = error.toString();
  final stackText = stack ?? '';
  return source == 'updateMangaDetail' ||
      stackText.contains('package:mangayomi/eval/') ||
      stackText.contains('package:d4rt/') ||
      stackText.contains('package:flutter_qjs/') ||
      text.startsWith('Runtime Error:') ||
      text.startsWith('SourceCodeException:') ||
      text.startsWith('JavaScriptError:') ||
      text.startsWith('JSException:') ||
      text.contains('Native error during bridged method call') ||
      text.contains('Undefined property or method') ||
      text.contains('eu.kanade.tachiyomi.extension') ||
      text.contains("is required for type with serial name") ||
      text.contains('returned a novel with no path');
}

enum CrashReportScope { app, extension, external }

CrashReportScope crashReportScope(CrashReport report) {
  if (isExtensionFailure(
    report.error,
    source: report.source,
    stack: report.stack,
  )) {
    return CrashReportScope.extension;
  }
  if (isExpectedFailure(report.error)) return CrashReportScope.external;
  return CrashReportScope.app;
}

bool isReportableFailure(CrashReport report) =>
    crashReportScope(report) == CrashReportScope.app;

String fingerprintOf(Object error) {
  final first = error.toString().split('\n').first.trim();
  return first.replaceAll(RegExp(r'\d+'), '#').toLowerCase();
}

String redact(String text) {
  var out = text.replaceAllMapped(
    RegExp(r'https?://(?:[^\s/@"\)]*@)?([^\s/"\)]+)(/[^\s"\)]*)?'),
    (m) => 'https://${m.group(1)}/...',
  );
  // Match to the last quote: a title may contain quotes
  const path =
      r'(?:\b[A-Z]:[\\/]|/(?:Users|home|Volumes|media|storage|sdcard|mnt'
      r'|data/user|data/data|var/mobile|var/containers|private/var)/)[^\n]*';
  out = out.replaceAllMapped(
    RegExp('(?<=["\'])$path(?=["\'])|$path', caseSensitive: false),
    (m) => '~${RegExp(r'\.[a-z0-9]{1,5}$').stringMatch(m[0]!.trim()) ?? ''}',
  );
  out = out.replaceAllMapped(
    RegExp(r'''(cookie)(["']?\s*[:=]\s*)([^\n"'}]+)''', caseSensitive: false),
    (m) => '${m.group(1)}${m.group(2)}<removed>',
  );
  out = out.replaceAllMapped(
    RegExp(
      r'(authorization|token|api[_-]?key|password|secret)'
      r'''(["']?\s*[:=]\s*["']?)((?:(?:bearer|basic)\s+)?[^\s,;"'}\)]+)''',
      caseSensitive: false,
    ),
    (m) => '${m.group(1)}${m.group(2)}<removed>',
  );
  return out;
}

class CrashReports {
  CrashReports._();

  static const _max = 10;
  static const _fileName = 'crash_reports.json';

  static final List<CrashReport> _reports = [];

  static final Set<String> _reported = {};

  static final List<CrashReport> _pending = [];
  static File? _file;
  static String? _screen;
  static bool _loaded = false;

  static set screen(String? value) => _screen = value;

  static final ValueNotifier<int> _count = ValueNotifier(0);

  static ValueListenable<int> get count => _count;

  static List<CrashReport> get reports => List.unmodifiable(_reports);

  static CrashReport? get latest => _reports.isEmpty ? null : _reports.last;

  static Future<void> init(Directory? directory) async {
    if (directory == null) return;
    _file = File(p.join(directory.path, _fileName));
    final loaded = <CrashReport>[];
    try {
      if (await _file!.exists()) {
        final decoded = jsonDecode(await _file!.readAsString());
        final entries =
            (decoded is Map ? decoded['reports'] as List? : null) ?? const [];
        for (final entry in entries) {
          if (entry is! Map) continue;
          final report = CrashReport.fromJson(Map<String, dynamic>.from(entry));
          if (report != null) _recordOccurrence(loaded, report);
        }
        if (decoded is Map) {
          for (final f in (decoded['reported'] as List?) ?? const []) {
            if (f is String) _reported.add(f);
          }
        }
      }
    } catch (_) {
      loaded.clear();
    }
    _reports
      ..clear()
      ..addAll(loaded);
    final hadPending = _pending.isNotEmpty;
    for (final report in _pending) {
      _recordOccurrence(_reports, report);
    }
    _pending.clear();
    _loaded = true;
    _trim();
    _recount();
    if (hadPending) _flush();
  }

  static void _recount() => _count.value = _reports
      .where((r) => isReportableFailure(r) && !wasReported(r))
      .length;

  /// Called from error handlers, must not throw or await
  static void record({
    required String source,
    required Object error,
    StackTrace? stack,
    String? screen,
  }) {
    try {
      final report = CrashReport(
        time: DateTime.now(),
        source: source,
        error: redact(error.toString()),
        stack: stack == null ? null : _trimStack(redact(stack.toString())),
        screen: screen ?? _screen,
      );
      final isNew = _recordOccurrence(_reports, report);
      if (!_loaded) _recordOccurrence(_pending, report);
      _trim();
      _recount();
      if (!_loaded) return;
      isNew ? _flush() : _flushSoon();
    } catch (_) {}
  }

  static bool wasReported(CrashReport report) =>
      _reported.contains(fingerprintOf(report.error));

  static void markReported(CrashReport report) {
    _reported.add(fingerprintOf(report.error));
    _recount();
    _flush();
  }

  static void clear() {
    _reports.clear();
    _pending.clear();
    _count.value = 0;
    _flush();
  }

  @visibleForTesting
  static void resetForTest() {
    _reports.clear();
    _pending.clear();
    _reported.clear();
    _flushTimer?.cancel();
    _flushTimer = null;
    _file = null;
    _screen = null;
    _loaded = false;
    _count.value = 0;
  }

  static void _trim() {
    while (_reports.length > _max) {
      final noise = _reports.indexWhere((r) => !isReportableFailure(r));
      _reports.removeAt(noise < 0 ? 0 : noise);
    }
  }

  static bool _recordOccurrence(List<CrashReport> reports, CrashReport report) {
    final existingIndex = reports.indexWhere(
      (existing) =>
          existing.source == report.source &&
          existing.screen == report.screen &&
          existing.error == report.error,
    );
    if (existingIndex == -1) {
      reports.add(report);
      return true;
    }

    final existing = reports.removeAt(existingIndex);
    reports.add(
      CrashReport(
        time: report.time,
        source: report.source,
        error: report.error,
        stack: report.stack ?? existing.stack,
        screen: report.screen,
        occurrences: existing.occurrences + report.occurrences,
      ),
    );
    return false;
  }

  static Timer? _flushTimer;

  static void _flushSoon() {
    _flushTimer ??= Timer(const Duration(seconds: 2), _flush);
  }

  static void _flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    final file = _file;
    if (file == null) return;
    try {
      file.writeAsStringSync(
        jsonEncode({
          'reports': _reports.map((e) => e.toJson()).toList(),
          'reported': _reported.toList(),
        }),
        flush: true,
      );
    } catch (_) {}
  }

  static String _trimStack(String stack) {
    const maxLines = 24;
    final lines = stack.split('\n');
    if (lines.length <= maxLines) return stack.trim();
    return [
      ...lines.take(maxLines),
      '... ${lines.length - maxLines} more frames',
    ].join('\n').trim();
  }
}
