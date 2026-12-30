import 'dart:async';
import 'dart:isolate';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mangayomi/eval/interface.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/models/video.dart';
import 'package:mangayomi/models/page.dart';
import 'package:mangayomi/models/danmaku.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/source_deadline.dart';
import 'package:mangayomi/repositories/db.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/services/http/image_download.dart';
import 'package:mangayomi/services/http/source_answers.dart';
import 'package:mangayomi/services/http/webview_address.dart';
import 'package:mangayomi/services/web_chapter_html.dart';
import 'package:mangayomi/src/rust/frb_generated.dart';
import 'package:mangayomi/utils/error_toast.dart';
import 'package:mangayomi/utils/log/log.dart';
import 'package:mangayomi/utils/log/logger.dart';

/// call is sent to a worker isolate, capture only sendable values
class _Question<T> {
  const _Question(this.source, this.proxyServer, this.call);

  final Source source;
  final String proxyServer;
  final Future<T> Function(ExtensionService service) call;
}

Future<String> _chapterText(
  ExtensionService service,
  String name,
  String url,
) async => cleanWebChapter(
  decodeWebChapterHtml(await service.getHtmlContent(name, url)),
  service.cleanHtmlContent,
  onError: (e) => recordError(
    'cleanHtmlContent failed: $e',
    source: 'getHtmlContent',
    level: LogLevel.warning,
  ),
);

class SourceWorkers {
  int size = 4;

  @visibleForTesting
  Duration patience = const Duration(minutes: 1);

  final _workers = <_Worker>[];

  Future<MPages?> getPopular({
    required Source source,
    required int page,
    String? proxyServer,
  }) => _ask(source, proxyServer, (service) => service.getPopular(page));

  Future<MPages?> getLatestUpdates({
    required Source source,
    required int page,
    String? proxyServer,
  }) => _ask(source, proxyServer, (service) => service.getLatestUpdates(page));

  Future<MPages?> search({
    required Source source,
    required String query,
    required int page,
    required List<dynamic> filters,
    String? proxyServer,
  }) => _ask(
    source,
    proxyServer,
    (service) => service.search(query, page, filters),
  );

  Future<MManga> getDetail({
    required Source source,
    required String url,
    String? proxyServer,
  }) => _ask(source, proxyServer, (service) => service.getDetail(url));

  /// Runs on this thread, videos may use the HLS proxy or a drive
  Future<List<Video>> getVideoList({
    required Source source,
    required String url,
    String? proxyServer,
  }) => _ask(
    source,
    proxyServer,
    (service) => service.getVideoList(url),
    lasting: true,
  );

  Future<List<Danmaku>> getDanmaku({
    required Source source,
    required String url,
    String? proxyServer,
  }) => _ask(source, proxyServer, (service) => service.getDanmaku(url));

  Future<List<PageUrl>> getPageList({
    required Source source,
    required String url,
    String? proxyServer,
  }) => _ask(source, proxyServer, (service) => service.getPageList(url));

  Future<Uint8List> getPicture({
    required Source source,
    required PageUrl page,
    required FetchPicture fetch,
  }) => _ask(
    source,
    null,
    (service) => (service as PictureSource).getPicture(page, fetch),
  );

  Future<Uint8List> getCover({
    required Source source,
    required String url,
    required FetchPicture fetch,
  }) => _ask(
    source,
    null,
    (service) => (service as PictureSource).getCover(url, fetch),
  );

  Future<String> getHtmlContent({
    required Source source,
    required String name,
    required String url,
    String? proxyServer,
  }) =>
      _ask(source, proxyServer, (service) => _chapterText(service, name, url));

  Future<Map<String, String>> getHeaders({
    required Source source,
    String? proxyServer,
  }) => _ask(source, proxyServer, (service) async => service.getHeaders());

  Future<T> _ask<T>(
    Source source,
    String? proxyServer,
    Future<T> Function(ExtensionService service) call, {
    bool lasting = false,
  }) async {
    final question = _Question<T>(source, proxyServer ?? '', call);
    final away =
        size > 0 &&
        switch (source.sourceCodeLanguage) {
          SourceCodeLanguage.lnreader => true,
          SourceCodeLanguage.javascript || SourceCodeLanguage.dart => !lasting,
          _ => false,
        };
    if (!away) return _askHere(question);
    final worker = _leastBusy();
    try {
      await worker.ready;
    } catch (error, stack) {
      recordError(error, stack: stack, source: 'source_workers');
      return _askHere(question);
    }
    return worker.ask(
      question,
      patience: patience,
      onSilence: () => _workers.remove(worker),
    );
  }

  Future<T> _askHere<T>(_Question<T> question) {
    Future<T> answer() => withExtensionService(
      question.source,
      question.proxyServer,
      question.call,
    );
    // No timeout, the Aidoku engine times out itself, queue included
    if (question.source.sourceCodeLanguage == SourceCodeLanguage.aidoku) {
      return answer();
    }
    return untilQuiet(
      patience,
      (_) => answer(),
      message: 'No response from ${question.source.name}',
    );
  }

  _Worker _leastBusy() {
    final least = minBy(_workers, (worker) => worker.questions);
    if (least != null && (least.questions == 0 || _workers.length >= size)) {
      return least..questions += 1;
    }
    final started = _Worker();
    _workers.add(started);
    unawaited(started.ended.then((_) => _workers.remove(started)));
    return started..questions += 1;
  }

  Future<void> stop() async {
    final workers = [..._workers];
    _workers.clear();
    await Future.wait([for (final worker in workers) worker.stop()]);
  }
}

final sourceWorkers = SourceWorkers();

typedef _Start = ({SendPort app, RootIsolateToken? token, String database});

typedef _Errand = ({
  _Question question,
  SendPort answers,
  int webviewPort,
  String webviewToken,
  bool logged,
});

typedef _Report = ({
  String error,
  String? stack,
  String source,
  LogLevel level,
});

class _Answer {
  const _Answer(this.value);

  final Object? value;
}

class _Failure {
  const _Failure(this.error, this.stack);

  final Object error;
  final String stack;
}

class _Worker {
  _Worker() {
    ready = _start()..ignore();
  }

  late final Future<void> ready;

  int questions = 0;

  late final Isolate _isolate;
  late final SendPort _port;
  final _ended = Completer<void>();
  Future<void> get ended => _ended.future;

  final _answers = <Completer<Object?>>{};

  bool _silent = false;

  Future<void> _start() async {
    final started = Completer<SendPort>();
    final heard = ReceivePort();
    void end() {
      heard.close();
      _ended.complete();
      final error = StateError('The worker for sources ended');
      for (final waiting in [started, ..._answers]) {
        if (!waiting.isCompleted) waiting.completeError(error);
      }
    }

    heard.listen((said) {
      switch (said) {
        case final SendPort port:
          started.complete(port);
        case (final LoggerLevel level, final String line):
          Logger.add(level, line);
        case final String line:
          debugPrint(line);
        case final _Report report:
          final stack = report.stack;
          recordError(
            report.error,
            stack: stack == null ? null : StackTrace.fromString(stack),
            source: report.source,
            level: report.level,
          );
        case null:
          end();
      }
    });
    try {
      _isolate = await Isolate.spawn(
        _work,
        (
          app: heard.sendPort,
          token: RootIsolateToken.instance,
          database: isar.directory!,
        ),
        onExit: heard.sendPort,
        errorsAreFatal: false,
        debugName: 'sources',
      );
    } catch (_) {
      end();
      started.future.ignore();
      rethrow;
    }
    _port = await started.future;
  }

  Future<T> ask<T>(
    _Question<T> question, {
    required Duration patience,
    required void Function() onSilence,
  }) async {
    final answer = Completer<Object?>();
    _answers.add(answer);
    late Timer silence;
    void wait() => silence = Timer(patience, () {
      _silent = true;
      onSilence();
      answer.completeError(
        TimeoutException('No response from ${question.source.name}', patience),
      );
    });
    final heard = ReceivePort()
      ..listen((said) {
        if (answer.isCompleted) return;
        switch (said) {
          case null:
            silence.cancel();
            wait();
            sourceAnswered();
          case final SourceAnswer of:
            hearAnswer(of);
          case _Answer(:final value):
            answer.complete(value);
          case _Failure(:final error, :final stack):
            answer.completeError(error, StackTrace.fromString(stack));
        }
      });
    wait();
    try {
      _port.send((
        question: question,
        answers: heard.sendPort,
        webviewPort: cfPort,
        webviewToken: webviewBridgeToken,
        logged: useLogger,
      ));
      return await answer.future as T;
    } finally {
      silence.cancel();
      heard.close();
      _answers.remove(answer);
      questions--;
      if (_silent && _answers.isEmpty) {
        _isolate.kill(priority: Isolate.immediate);
      }
    }
  }

  Future<void> stop() async {
    try {
      await ready;
    } catch (_) {
      return;
    }
    _port.send(null);
    await ended.timeout(
      const Duration(seconds: 2),
      onTimeout: () => _isolate.kill(priority: Isolate.immediate),
    );
  }
}

void _work(_Start start) {
  final app = start.app;
  keepError = (error, stack, source, level) => app.send((
    error: '$error',
    stack: stack?.toString(),
    source: source,
    level: level,
  ));
  Logger.add = (level, line) => app.send((level, line));
  void record(Object error, StackTrace stack) =>
      recordError(error, stack: stack, source: 'source_workers');
  runZonedGuarded(
    () async {
      try {
        if (start.token case final token?) {
          BackgroundIsolateBinaryMessenger.ensureInitialized(token);
        }
        await initializeDateFormatting();
        // Else MClient uses Dart's HTTP client, which some sites refuse
        await RustLib.init().catchError(record);
        isar = await StorageProvider().initDB(start.database);
      } catch (error, stack) {
        record(error, stack);
        Isolate.exit();
      }
      final questions = ReceivePort();
      app.send(questions.sendPort);
      await for (final errand in questions.takeWhile((said) => said != null)) {
        unawaited(_run(errand as _Errand));
      }
      await isar.close();
      Isolate.exit();
    },
    record,
    zoneSpecification: ZoneSpecification(
      print: (_, _, _, line) => app.send(line),
    ),
  );
}

Future<void> _run(_Errand errand) async {
  final to = errand.answers;
  final question = errand.question;
  cfPort = errand.webviewPort;
  webviewBridgeToken = errand.webviewToken;
  useLogger = errand.logged;
  try {
    final value = await tellingAnswers(
      to.send,
      () => hearingAnswers(
        () => to.send(null),
        () => withExtensionService(
          question.source,
          question.proxyServer,
          question.call,
        ),
      ),
    );
    to.send(_Answer(value));
  } catch (error, stack) {
    try {
      to.send(_Failure(error, '$stack'));
    } catch (_) {
      // Some error objects can't be sent between isolates
      to.send(_Failure('$error', '$stack'));
    }
  }
}
