import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/services/m_extension_server.dart';
import 'package:mangayomi/eval/javascript/js_errors.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:mangayomi/services/http/source_answers.dart';
import 'package:mangayomi/services/source_workers.dart';
import 'package:mangayomi/services/source_failure.dart';
import 'package:mangayomi/utils/error_toast.dart';

class SourceCheckResult {
  const SourceCheckResult({
    required this.took,
    this.problem,
    this.status,
    this.detail,
    this.check,
  });

  final SourceProblem? problem;

  final int? status;
  final Duration took;

  final String? detail;

  final String? check;

  static const slowAfter = Duration(seconds: 5);

  bool get slow => problem == null && took > slowAfter;

  Map<String, dynamic> toJson() => {
    'ms': took.inMilliseconds,
    'problem': ?problem?.name,
    'status': ?status,
    'detail': ?detail,
    'check': ?check,
  };

  factory SourceCheckResult.fromJson(Map<String, dynamic> json) =>
      SourceCheckResult(
        took: Duration(milliseconds: json['ms'] as int? ?? 0),
        problem: SourceProblem.values.asNameMap()[json['problem']],
        status: json['status'] as int?,
        detail: json['detail'] as String?,
        check: json['check'] as String?,
      );
}

typedef AskSource = Future<MPages?> Function(Source source, String call);

Future<MPages?> _askSource(Source source, String call) {
  final proxyServer =
      MExtensionServerPlatform.forThisRun ??
      settingsRepository.currentOrNull?.androidProxyServer;
  return call == 'getPopular'
      ? sourceWorkers.getPopular(
          source: source,
          page: 1,
          proxyServer: proxyServer,
        )
      : sourceWorkers.getLatestUpdates(
          source: source,
          page: 1,
          proxyServer: proxyServer,
        );
}

class SourceCheck extends ChangeNotifier {
  SourceCheck({
    this.ask = _askSource,
    this.limit = const Duration(seconds: 25),
  });

  final AskSource ask;

  final Duration limit;

  static const atOnce = 3;

  bool get running => _running;
  bool _running = false;

  DateTime? get lastRun => _lastRun;
  DateTime? _lastRun;

  Map<int, SourceCheckResult> get results => _results;
  final _results = <int, SourceCheckResult>{};

  Set<int> get asking => _asking;
  final _asking = <int>{};

  List<int> get order => _order;
  List<int> _order = const [];

  int get total => _total;
  int _total = 0;

  int _run = 0;
  bool _loaded = false;

  void load() {
    if (_loaded) return;
    _loaded = true;
    final stored = settingsRepository.currentOrNull?.sourceCheckReport;
    if (stored == null) return;
    try {
      final json = jsonDecode(stored) as Map<String, dynamic>;
      _lastRun = DateTime.fromMillisecondsSinceEpoch(json['at'] as int);
      (json['results'] as Map<String, dynamic>).forEach((id, result) {
        _results[int.parse(id)] = SourceCheckResult.fromJson(
          result as Map<String, dynamic>,
        );
      });
      _total = _results.length;
    } catch (e, stack) {
      recordError(e, stack: stack, source: 'source_check');
    }
  }

  Future<void> start(List<Source> sources) async {
    if (_running || sources.isEmpty) return;
    final run = ++_run;
    final inOrder = [
      ...sources.where((s) => _results[s.id]?.problem != null),
      ...sources.where((s) => _results[s.id]?.problem == null),
    ];
    _order = [for (final source in inOrder) source.id!];
    _loaded = true;
    _running = true;
    _lastRun = DateTime.now();
    _results.clear();
    _asking.clear();
    _total = sources.length;
    notifyListeners();
    final waiting = Queue.of(inOrder);
    Future<void> worker() async {
      while (run == _run && _running && waiting.isNotEmpty) {
        final source = waiting.removeFirst();
        _asking.add(source.id!);
        notifyListeners();
        final result = await _check(source);
        if (run != _run) return;
        _asking.remove(source.id);
        _results[source.id!] = result;
        if (!_running) _save();
        notifyListeners();
      }
    }

    await Future.wait([for (var i = 0; i < atOnce; i++) worker()]);
    if (run != _run || !_running) return;
    _running = false;
    _save();
    notifyListeners();
  }

  Future<void> again(Source source) async {
    if (_running && !_results.containsKey(source.id)) return;
    if (!_asking.add(source.id!)) return;
    notifyListeners();
    final run = _run;
    final result = await _check(source);
    if (run != _run) return;
    _asking.remove(source.id);
    _results[source.id!] = result;
    _save();
    notifyListeners();
  }

  void stop() {
    if (!_running) return;
    _running = false;
    _save();
    notifyListeners();
  }

  Future<SourceCheckResult> _check(Source source) async {
    final log = SourceRequestLog(quiet: true);
    final watch = Stopwatch()..start();
    try {
      final pages = await log
          .run(() async {
            try {
              return await ask(source, 'getPopular');
            } catch (e) {
              if (!isNotImplementedError('$e')) rethrow;
              return ask(source, 'getLatestUpdates');
            }
          })
          .timeout(limit);
      final listed = pages?.list.isNotEmpty ?? false;
      return SourceCheckResult(
        took: watch.elapsed,
        problem: listed ? null : sourceProblem(null, log),
        status: listed ? null : log.status,
        check: listed ? null : log.check,
      );
    } catch (e) {
      return SourceCheckResult(
        took: watch.elapsed,
        problem: sourceProblem(e, log),
        status: log.status,
        detail: errorToastMessage(e),
        check: log.check,
      );
    }
  }

  void _save() {
    final report = jsonEncode({
      'at': _lastRun!.millisecondsSinceEpoch,
      'results': {
        for (final MapEntry(:key, :value) in _results.entries)
          '$key': value.toJson(),
      },
    });
    unawaited(settingsRepository.update((s) => s.sourceCheckReport = report));
  }
}

SourceCheck sourceCheck = SourceCheck();
