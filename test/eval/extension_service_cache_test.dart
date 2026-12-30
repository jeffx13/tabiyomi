import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/eval/interface.dart';
import 'package:mangayomi/eval/lib.dart';
import 'package:mangayomi/models/source.dart';

class _Service implements ExtensionService {
  bool disposed = false;

  @override
  void dispose() => disposed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final built = <int, _Service>{};
  setUp(() {
    built.clear();
    createExtensionService = (source, _) => built[source.id!] = _Service();
  });
  tearDown(() => createExtensionService = getExtensionService);

  Source aidoku(int id) => Source()
    ..id = id
    ..sourceCodeLanguage = SourceCodeLanguage.aidoku;

  test('an evicted engine finishes the call running on it', () async {
    final running = Completer<void>();
    final call = withExtensionService(aidoku(100), '', (_) => running.future);
    for (var id = 101; id <= 106; id++) {
      await withExtensionService(aidoku(id), '', (_) async {});
    }
    expect(built[100]!.disposed, isFalse, reason: 'its call is still running');
    running.complete();
    await call;
    expect(built[100]!.disposed, isTrue, reason: 'evicted, so disposed now');
  });

  test('an idle engine is disposed when it is evicted', () async {
    for (var id = 200; id <= 206; id++) {
      await withExtensionService(aidoku(id), '', (_) async {});
    }
    expect(built[200]!.disposed, isTrue);
    expect(built[206]!.disposed, isFalse, reason: 'still cached');
  });

  test('a source is run anew once its settings changed', () async {
    await withExtensionService(aidoku(300), '', (_) async {});
    await withExtensionService(aidoku(30), '', (_) async {});
    final before = built[30]!;

    forgetExtensionService(30);
    await withExtensionService(aidoku(30), '', (_) async {});

    expect(before.disposed, isTrue);
    expect(built[30], isNot(same(before)));
    expect(built[300]!.disposed, isFalse);
  });
}
