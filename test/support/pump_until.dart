import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/repositories/db_write_queue.dart';

Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  String what = 'the condition',
  Duration timeout = const Duration(seconds: 10),
  Duration step = const Duration(milliseconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TestFailure('Waited $timeout for $what');
    }
    await aMoment(tester);
    await tester.pump(step);
  }
}

Future<void> aMoment(WidgetTester tester) => tester.runAsync(
  () => Future<void>.delayed(const Duration(milliseconds: 1)),
);

Future<void> pumpFrames(
  WidgetTester tester,
  int times, {
  Duration step = const Duration(milliseconds: 100),
}) async {
  for (var i = 0; i < times; i++) {
    await aMoment(tester);
    await tester.pump(step);
  }
}

Future<void> waitUntil(
  bool Function() done, {
  String what = 'the condition',
  Duration timeout = const Duration(seconds: 10),
  Duration step = const Duration(milliseconds: 1),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TestFailure('Waited $timeout for $what');
    }
    await Future<void>.delayed(step);
  }
}

/// Can hang without pumping: page reads hold Isar's one thread per core
Future<void> whilePumping(
  WidgetTester tester,
  Future<void> Function() work, {
  String what = 'the work',
}) async {
  var done = false;
  await tester.runAsync(() async {
    unawaited(work().whenComplete(() => done = true));
  });
  await pumpUntil(tester, () => done, what: what);
}

/// A write left in a dead widget test zone blocks every later one
Future<void> handOverQueue(WidgetTester tester) =>
    whilePumping(tester, () => dbWriteQueue.run(() {}), what: 'the last write');

Future<void> unmountAndClose(WidgetTester tester, Isar db) async {
  await tester.pumpWidget(const SizedBox());
  await handOverQueue(tester);
  await whilePumping(
    tester,
    () => db.close(deleteFromDisk: true),
    what: 'the database to close',
  );
}

/// Page reads must finish inside the test or closing the DB hangs forever
void testPage(
  String name,
  WidgetTesterCallback body, {
  TestVariant<Object?> variant = const DefaultTestVariant(),
}) => testWidgets(name, (tester) async {
  await body(tester);
  await tester.pumpWidget(const SizedBox());
  await handOverQueue(tester);
  await pumpFrames(tester, 6);
}, variant: variant);
