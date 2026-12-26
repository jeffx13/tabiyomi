import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http_interceptor/http_interceptor.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/http/source_answers.dart';
import 'package:mangayomi/services/source_check.dart';
import 'package:mangayomi/services/source_failure.dart';

import '../support/pump_until.dart';
import '../support/test_db.dart';

Source _source(int id) =>
    Source(id: id, name: 'S$id', lang: 'en', itemType: ItemType.manga);

MPages _page([int titles = 1]) => MPages(
  list: [for (var i = 0; i < titles; i++) MManga(name: 'T$i', link: '/$i')],
);

Future<void> _answered(int status, [Map<String, String> headers = const {}]) =>
    LoggerInterceptor(true).interceptResponse(
      response: Response(
        '',
        status,
        headers: headers,
        request: Request('GET', Uri.parse('https://site.test/')),
      ),
    );

void main() {
  setUpAll(openTestDb);

  test('each source is told apart by what it answered', () async {
    final asked = <String>[];
    final answers = <int, Future<MPages?> Function(String)>{
      1: (_) async => _page(),
      2: (_) async => _page(0),
      3: (call) async => call == 'getPopular'
          ? throw Exception('getPopular not implemented')
          : _page(),
      4: (_) async {
        await _answered(403);
        return _page(0);
      },
      5: (_) async {
        await _answered(503, {'cf-mitigated': 'challenge'});
        throw Exception('Unexpected token < in JSON');
      },
      6: (_) async => throw Exception('failed host lookup: site.test'),
      7: (_) async => throw Exception('HTTP 429 Too Many Requests'),
      8: (_) async => throw Exception("cannot read property 'x' of null"),
    };
    final check = SourceCheck(
      ask: (source, call) {
        asked.add('${source.id} $call');
        return answers[source.id]!(call);
      },
    );
    await check.start([for (final id in answers.keys) _source(id)]);

    expect(
      {for (final e in check.results.entries) e.key: e.value.problem},
      {
        1: null,
        2: SourceProblem.empty,
        3: null,
        4: SourceProblem.refused,
        5: SourceProblem.browserCheck,
        6: SourceProblem.siteNotFound,
        7: SourceProblem.busy,
        8: SourceProblem.extension,
      },
    );
    expect(check.results[4]!.status, 403);
    expect(check.results[8]!.detail, contains('cannot read property'));
    expect(asked.where((a) => a.startsWith('3 ')), [
      '3 getPopular',
      '3 getLatestUpdates',
    ]);
    expect(asked, hasLength(9));

    late SourceCheck again;
    await waitUntil(() {
      again = SourceCheck()..load();
      return again.results.length == answers.length;
    }, what: 'the results to be kept');
    expect(again.results[5]!.problem, SourceProblem.browserCheck);
    expect(again.results[5]!.check, 'https://site.test/');
    expect(again.results[1]!.problem, isNull);
    expect(
      again.lastRun!.millisecondsSinceEpoch,
      check.lastRun!.millisecondsSinceEpoch,
    );
  });

  test('a source that never answers is given up', () async {
    final check = SourceCheck(
      limit: const Duration(milliseconds: 1),
      ask: (_, _) => Completer<MPages?>().future,
    );
    await check.start([_source(9)]);
    expect(check.results[9]!.problem, SourceProblem.timedOut);
  });

  test('three at a time, once each, until it is stopped', () async {
    final waiting = <int, Completer<MPages?>>{};
    final check = SourceCheck(
      ask: (source, _) => (waiting[source.id!] = Completer<MPages?>()).future,
    );
    final sources = [for (var id = 1; id <= 6; id++) _source(id)];
    final done = check.start(sources);
    await Future<void>.delayed(Duration.zero);
    expect(waiting.keys, [1, 2, 3]);

    unawaited(check.start(sources));
    waiting[1]!.complete(_page());
    await Future<void>.delayed(Duration.zero);
    expect(waiting.keys, [1, 2, 3, 4]);

    check.stop();
    expect(check.running, isFalse);
    for (final id in [2, 3, 4]) {
      waiting[id]!.complete(_page());
    }
    await done;
    expect(waiting.keys, [1, 2, 3, 4]);
    expect(check.results.keys.toSet(), {1, 2, 3, 4});
  });

  test('the ones that failed are asked first the next time', () async {
    final asked = <int>[];
    final check = SourceCheck(
      ask: (source, _) async {
        asked.add(source.id!);
        return _page(source.id! > 4 ? 0 : 1);
      },
    );
    final sources = [for (var id = 1; id <= 6; id++) _source(id)];
    await check.start(sources);
    expect(asked, [1, 2, 3, 4, 5, 6]);
    asked.clear();
    await check.start(sources);
    expect(asked, [5, 6, 1, 2, 3, 4]);
    expect(check.order, asked);
  });

  test('one that answered is asked again while the check goes on', () async {
    final asked = <int, List<Completer<MPages?>>>{};
    final check = SourceCheck(
      ask: (source, _) {
        final answer = Completer<MPages?>();
        (asked[source.id!] ??= []).add(answer);
        return answer.future;
      },
    );
    final sources = [for (var id = 1; id <= 4; id++) _source(id)];
    final done = check.start(sources);
    await Future<void>.delayed(Duration.zero);
    asked[1]!.single.complete(_page(0));
    await Future<void>.delayed(Duration.zero);
    expect(check.results[1]!.problem, SourceProblem.empty);

    final again = check.again(sources.first);
    unawaited(check.again(sources[1]));
    expect(asked[2], hasLength(1));
    asked[1]!.last.complete(_page());
    await again;
    expect(check.results[1]!.problem, isNull);
    expect(check.running, isTrue);

    for (final id in [2, 3, 4]) {
      asked[id]!.single.complete(_page());
    }
    await done;
    expect(check.running, isFalse);
  });
}
