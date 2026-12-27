import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/crash_report.dart';
import 'package:mangayomi/services/http/rhttp/rhttp_client.dart';
import 'package:mangayomi/services/crash_report_issue.dart';
import 'package:mangayomi/services/crash_screen.dart';
import 'package:mangayomi/utils/app_identity.dart';
import 'package:path/path.dart' as p;

void main() {
  group('redaction', () {
    test('a url keeps its host and loses everything after it', () {
      expect(
        redact('Failed to load https://example.test/manga/one-piece/ch-1.jpg'),
        'Failed to load https://example.test/...',
      );
    });

    test('a file keeps its kind and loses where it is, title and account', () {
      for (final path in [
        "/storage/emulated/0/Tabiyomi/Source (EN)/Don't Look, Secret/1.cbz",
        '/var/mobile/Containers/Data/Application/ID/local/Secret (2).cbz',
        '/Users/somebody/Documents/Secret/1.cbz',
        r"D:\Manga\Source (EN)\The Heroes' Secret\1.cbz",
        r'C:\Users\somebody\Secret\1.cbz',
      ]) {
        expect(
          redact("Cannot open file, path = '$path' (OS Error: No, errno = 2)"),
          "Cannot open file, path = '~.cbz' (OS Error: No, errno = 2)",
        );
        expect(
          redact('Cannot open $path\nand more'),
          'Cannot open ~.cbz\nand more',
        );
      }
    });

    test('anything credential-shaped is removed, not just masked in part', () {
      final out = redact(
        '{cookie: cf_clearance=abc123, authorization: Bearer x}',
      );
      expect(out, isNot(contains('abc123')));
      expect(out, isNot(contains('Bearer')));
      expect(out, contains('<removed>'));
    });

    test('a bearer token, every cookie pair and url userinfo are removed', () {
      final out = redact(
        'Authorization: Bearer eyJabc.def.ghi\nCookie: sid=abc; cf_clearance=xyz\n'
        'https://user:pass@example.test/x',
      );
      expect(out, isNot(contains('eyJabc')));
      expect(out, isNot(contains('cf_clearance')));
      expect(out, isNot(contains('pass')));
      expect(out, contains('https://example.test/...'));
    });

    test('an ordinary message is left alone', () {
      expect(
        redact('RangeError: index out of range'),
        'RangeError: index out of range',
      );
    });
  });

  group('likely cause', () {
    test('names the ones worth naming', () {
      expect(
        LikelyCause.of('SocketException: Failed host lookup'),
        LikelyCause.network,
      );
      expect(
        LikelyCause.of(
          'IsarError: Cannot perform this operation from within an active transaction',
        ),
        LikelyCause.nestedWrite,
      );
      expect(
        LikelyCause.of('UnimplementedError: Sharing files not supported'),
        LikelyCause.unsupported,
      );
    });

    test('stays quiet rather than guessing at something it does not know', () {
      expect(LikelyCause.of('Something entirely novel went wrong'), isNull);
    });
  });

  group('the kept reports', () {
    late Directory directory;

    setUp(() async {
      directory = Directory.systemTemp.createTempSync('crash_reports');
      CrashReports.resetForTest();
      await CrashReports.init(directory);
    });

    tearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    File file() => File(p.join(directory.path, 'crash_reports.json'));

    test('a recorded error survives a restart', () async {
      CrashReports.screen = '/mangaDetail';
      CrashReports.record(
        source: 'FlutterError',
        error: StateError('boom'),
        stack: StackTrace.fromString('#0 somewhere'),
      );

      await CrashReports.init(directory);

      expect(CrashReports.reports, hasLength(1));
      expect(CrashReports.latest!.error, contains('boom'));
      expect(CrashReports.latest!.screen, '/mangaDetail');
    });

    test(
      'the file is capped rather than grown for the life of the install',
      () async {
        for (var i = 0; i < 30; i++) {
          CrashReports.record(source: 'test', error: 'error $i');
        }

        expect(CrashReports.reports, hasLength(10));
        expect(CrashReports.reports.first.error, 'error 20');
        final stored = jsonDecode(file().readAsStringSync()) as Map;
        expect(stored['reports'], hasLength(10));
      },
    );

    test('network failures make room for each other, not the app faults', () {
      CrashReports.record(source: 'test', error: StateError('boom'));
      for (var i = 0; i < 10; i++) {
        CrashReports.record(
          source: 'sync',
          error: 'SyncHostUnreachable: no route to host',
          screen: '/$i',
        );
      }

      expect(CrashReports.reports, hasLength(10));
      expect(CrashReports.reports.first.error, contains('boom'));
      expect(CrashReports.count.value, 1);
    });

    test('identical errors are folded into one useful entry', () {
      for (var i = 0; i < 3; i++) {
        CrashReports.record(
          source: 'FlutterError',
          error: 'Bad state: Failed to load https://example.test/image.jpg',
          screen: '/browse',
        );
      }

      expect(CrashReports.reports, hasLength(1));
      expect(CrashReports.latest!.occurrences, 3);
    });

    testWidgets('a burst of repeats is written once, shortly after', (
      tester,
    ) async {
      for (var i = 0; i < 3; i++) {
        CrashReports.record(source: 'test', error: 'same');
      }
      Map stored() => jsonDecode(file().readAsStringSync()) as Map;
      expect((stored()['reports'] as List).single['occurrences'], isNull);

      await tester.pump(const Duration(seconds: 3));

      expect((stored()['reports'] as List).single['occurrences'], 3);
    });

    test('the same generic message on different screens stays separate', () {
      CrashReports.record(
        source: 'FlutterError',
        error: 'Null check operator used on a null value',
        screen: '/library',
      );
      CrashReports.record(
        source: 'FlutterError',
        error: 'Null check operator used on a null value',
        screen: '/extensionServer',
      );

      expect(CrashReports.reports, hasLength(2));
    });

    test('a corrupt file loses the history rather than the launch', () async {
      file().writeAsStringSync('not json at all');

      await CrashReports.init(directory);

      expect(CrashReports.reports, isEmpty);
    });

    test('recording before storage is ready is not lost', () async {
      CrashReports.resetForTest();
      final fresh = Directory.systemTemp.createTempSync('crash_early');
      addTearDown(() => fresh.deleteSync(recursive: true));

      CrashReports.record(source: 'startup', error: 'DB init failed');
      await CrashReports.init(fresh);

      expect(
        CrashReports.reports.map((e) => e.error),
        contains('DB init failed'),
      );
      expect(File(p.join(fresh.path, 'crash_reports.json')).existsSync(), true);
    });

    test('is kept, but does not interrupt the reader', () async {
      CrashReports.record(
        source: 'FlutterError',
        error: 'Bad state: Failed to load https://example.test/...',
      );

      expect(CrashReports.reports, hasLength(1), reason: 'still recorded');
      expect(CrashReports.count.value, 0);
    });

    test(
      'an extension failure is kept without becoming an unseen app bug',
      () async {
        CrashReports.record(
          source: 'updateMangaDetail',
          error: 'FormatException: malformed source payload',
        );

        expect(CrashReports.reports, hasLength(1));
        expect(CrashReports.count.value, 0);
      },
    );
  });

  test('the count follows what is recorded and cleared', () {
    CrashReports.resetForTest();
    CrashReports.record(source: 'FlutterError', error: 'first');
    expect(CrashReports.count.value, 1);
    CrashReports.clear();
    expect(CrashReports.count.value, 0);
  });

  group('a failure', () {
    test('is the app\'s, an extension\'s or from outside, and only the app\'s '
        'can be reported', () {
      for (final (source, error, scope) in [
        for (final error in [
          'IsarError: An async write transaction is already in progress',
          'Null check operator used on a null value',
          'PanicException(Expect rustls-platform-verifier)',
        ])
          ('FlutterError', error, CrashReportScope.app),
        (
          'runZonedGuarded',
          'Null check operator used on a null value',
          CrashReportScope.app,
        ),
        for (final error in [
          'Bad state: Failed to load https://manhwaz.com/...',
          'Bad state: Failed to load data:image/gif;base64,x',
          "SocketException: Failed host lookup: 'x.test'",
          'No such host is known (mangapill.comhttps)',
          'Cloudflare challenge did not pass',
          'Request failed\nstatusCode: 403',
          'Request failed\nHTTP status code = 500',
          '${RhttpException('Request failed', 'hyper::Error(Io)', Uri())}',
          'RhttpException: Connection error, uri=https://a.example',
          'Exception: Could not decompress image.',
          'Exception: Invalid image data',
        ])
          ('FlutterError', error, CrashReportScope.external),
        for (final error in [
          "Runtime Error: Undefined property or method 'toList' on bi<qOb>.",
          "Native error during bridged method call 'forEach' on List",
          "Field 'largeImage' is required for type with serial name 'eu.kanade.tachiyomi.extension.en.atsumaru.MangaDto', but it was missing at path: \$.mangaPage",
          'Exception: The source returned a novel with no path, so it cannot be opened. This is the extension rather than Tabiyomi.',
        ])
          ('FlutterError', error, CrashReportScope.extension),
        for (final error in [
          'FormatException: Scheme not starting with alphabetic character',
          'Source response failed\nstatusCode: 500',
          'No such host is known (mangapill.comhttps)\nstatusCode: 500',
        ])
          ('updateMangaDetail', error, CrashReportScope.extension),
      ]) {
        final report = CrashReport(
          time: DateTime.utc(2026),
          source: source,
          error: error,
        );
        final reason = '$source: $error';

        expect(crashReportScope(report), scope, reason: reason);
        expect(
          isReportableFailure(report),
          scope == CrashReportScope.app,
          reason: reason,
        );
      }
    });

    test('from the interpreter is told by its frames', () {
      expect(
        isExtensionFailure(
          'Bad state: no element',
          source: 'FlutterError',
          stack: '#0 package:mangayomi/eval/javascript/service.dart:10',
        ),
        true,
      );
    });
  });

  group('reporting the same fault twice', () {
    late Directory directory;

    setUp(() async {
      CrashReports.resetForTest();
      directory = Directory.systemTemp.createTempSync('reported');
      await CrashReports.init(directory);
    });

    tearDown(() {
      CrashReports.resetForTest();
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    test('is refused once it has been sent', () {
      CrashReports.record(source: 'test', error: 'PanicException(boom)');
      final report = CrashReports.latest!;

      expect(CrashReports.wasReported(report), false);
      expect(CrashReports.count.value, 1);
      CrashReports.markReported(report);
      expect(CrashReports.wasReported(report), true);
      expect(CrashReports.count.value, 0);
    });

    test('matches the same fault across runs, ids and all', () {
      expect(
        fingerprintOf('Failed at offset 4821 in isolate 3'),
        fingerprintOf('Failed at offset 9902 in isolate 7'),
      );
      expect(
        fingerprintOf('Null check operator used on a null value'),
        isNot(fingerprintOf('Bad state: no element')),
      );
    });

    test('survives a restart, or the reader is asked again', () async {
      CrashReports.record(source: 'test', error: 'PanicException(boom)');
      CrashReports.markReported(CrashReports.latest!);

      CrashReports.resetForTest();
      await CrashReports.init(directory);

      expect(CrashReports.wasReported(CrashReports.latest!), true);
    });

    test(
      'an error raised while the file loads counts once, after it',
      () async {
        File(p.join(directory.path, 'crash_reports.json')).writeAsStringSync(
          '{"reports":[{"time":"2026-08-25T10:00:00.000","source":"test","error":"old"}]}',
        );
        CrashReports.resetForTest();

        final loading = CrashReports.init(directory);
        CrashReports.record(source: 'test', error: 'startup');
        await loading;

        expect(CrashReports.reports.map((r) => r.error), ['old', 'startup']);
        expect(CrashReports.latest!.occurrences, 1);
      },
    );
  });

  group('the issue link', () {
    final report = CrashReport(
      time: DateTime.utc(2026, 8, 22, 21, 35),
      source: 'PlatformDispatcher',
      error: 'RangeError: index 4 is outside a list of length 2',
      stack: '#0 somewhere\n#1 elsewhere',
      screen: '/browse',
    );

    test('opens the repository form with the fields already filled', () {
      final url = buildIssueUrl(report, appVersion: '0.8.8', device: 'Pixel 5');

      expect(url.host, 'github.com');
      expect(url.path, '/$appRepository/issues/new');
      expect(url.queryParameters['template'], 'report_issue.yml');
      expect(url.queryParameters['app-version'], '0.8.8');
      expect(url.queryParameters['device'], 'Pixel 5');
      expect(url.queryParameters['title'], contains('RangeError'));
      expect(url.queryParameters['title'], contains('/browse'));
    });

    test('says what happened and what the app thinks caused it', () {
      final url = buildIssueUrl(report, appVersion: '0.8.8', device: 'Pixel 5');

      expect(url.queryParameters['reproduce-steps'], contains('/browse'));
      expect(url.queryParameters['actual-behavior'], contains('RangeError'));
      expect(url.queryParameters['actual-behavior'], contains('Likely cause'));
      expect(url.queryParameters['other-details'], contains('#0 somewhere'));
    });

    test('refuses to build links for external and extension failures', () {
      final external = CrashReport(
        time: DateTime.utc(2026),
        source: 'FlutterError',
        error: 'Bad state: Failed to load https://cdn.example/...',
      );
      final extension = CrashReport(
        time: DateTime.utc(2026),
        source: 'updateMangaDetail',
        error: 'FormatException: malformed source payload',
      );

      expect(
        () => buildIssueUrl(external, appVersion: '1', device: 'x'),
        throwsArgumentError,
      );
      expect(
        () => buildIssueUrl(extension, appVersion: '1', device: 'x'),
        throwsArgumentError,
      );
    });

    test(
      'a long stack is truncated rather than silently dropped by GitHub',
      () {
        final huge = CrashReport(
          time: DateTime.utc(2026),
          source: 'test',
          error: 'boom',
          stack: List.filled(500, '#0 a very long frame indeed').join('\n'),
        );

        final url = buildIssueUrl(huge, appVersion: '1', device: 'x');

        expect(url.queryParameters['other-details']!.length, lessThan(2600));
        expect(url.queryParameters['other-details'], contains('truncated'));
      },
    );

    test('the complete encoded link stays within GitHub-safe bounds', () {
      final huge = CrashReport(
        time: DateTime.utc(2026),
        source: 'test',
        error: List.filled(500, 'failure with punctuation: []').join(' '),
        stack: List.filled(500, '#0 a very long frame indeed').join('\n'),
      );
      final logs = List.filled(
        500,
        '[time][source] another long diagnostic line',
      ).join('\n');

      final url = buildIssueUrl(
        huge,
        appVersion: '1',
        device: 'desktop',
        logs: logs,
      );

      expect(url.toString().length, lessThanOrEqualTo(6000));
      expect(url.queryParameters['actual-behavior'], contains('failure'));
    });
  });

  group('the screen a crash names', () {
    setUp(CrashReports.resetForTest);
    tearDown(CrashReports.resetForTest);

    String? screenOf(String? location) {
      CrashReports.resetForTest();
      recordCrashScreen(location);
      CrashReports.record(source: 'test', error: StateError('x'));
      return CrashReports.latest!.screen;
    }

    test('is the first path segment, without ids or queries', () {
      expect(screenOf('/mangaDetail/1234?x=1'), '/mangaDetail');
      expect(screenOf('/'), '/');
      expect(screenOf(null), isNull);
    });
  });
}
