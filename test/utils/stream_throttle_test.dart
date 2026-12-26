import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/stream_throttle.dart';

void main() {
  testWidgets('the first event passes at once, a burst ends on its latest', (
    tester,
  ) async {
    final source = StreamController<int>();
    final seen = <int>[];
    // Awaiting cancel hangs: it completes outside the fake clock's zone
    throttleLatest(
      source.stream,
      const Duration(milliseconds: 500),
    ).listen(seen.add);
    source.add(1);
    await tester.pump();
    expect(seen, [1]);
    source
      ..add(2)
      ..add(3)
      ..add(4);
    await tester.pump(const Duration(milliseconds: 499));
    expect(seen, [1]);
    await tester.pump(const Duration(milliseconds: 1));
    expect(seen, [1, 4]);
    await tester.pump(const Duration(seconds: 1));
    source.add(5);
    await tester.pump();
    expect(seen, [1, 4, 5]);
    source.add(6);
    await source.close();
    await tester.pump();
    expect(seen, [1, 4, 5, 6]);
  });

  testWidgets('what changed while nobody looked is read once', (tester) async {
    final changes = StreamController<void>();
    var reads = 0;
    final seen = <int>[];
    final looking = rereading(
      changes.stream,
      () async => ++reads,
    ).listen(seen.add);
    changes.add(null);
    await tester.pump();
    expect(seen, [1]);

    looking.pause();
    for (var i = 0; i < 300; i++) {
      changes.add(null);
    }
    await tester.pump();
    expect(reads, 1);
    looking.resume();
    await tester.pump();
    expect(seen, [1, 2]);
    unawaited(looking.cancel());
    unawaited(changes.close());
  });

  testWidgets('a change during a read, or within the pace, is read after it', (
    tester,
  ) async {
    final changes = StreamController<void>();
    final answers = <Completer<int>>[];
    final seen = <int>[];
    rereading(
      changes.stream,
      () => (answers..add(Completer())).last.future,
      pace: const Duration(milliseconds: 500),
    ).listen(seen.add);
    changes.add(null);
    await tester.pump();
    changes
      ..add(null)
      ..add(null);
    await tester.pump();
    expect(answers, hasLength(1));
    answers.single.complete(1);
    await tester.pump(const Duration(milliseconds: 499));
    expect(seen, [1]);
    expect(answers, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(answers, hasLength(2));
    answers.last.complete(2);
    await changes.close();
    await tester.pump(const Duration(milliseconds: 500));
    expect(seen, [1, 2]);
  });
}
