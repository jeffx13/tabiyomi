import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/download_manager/download_round.dart';

void main() {
  test('what stays failed is told once the queue is empty', () async {
    var empty = false, triesAgain = false;
    final failed = <int>{};
    final told = <(int, List<int>)>[];
    final round = DownloadRound(
      queueEmpty: () async => empty,
      stillFailed: failed.contains,
      triesAgain: () => triesAgain,
    );
    Future<void> settle() => round.settle((done, ids) => told.add((done, ids)));
    void fail(int id) {
      failed.add(id);
      round.failed(id);
    }

    round
      ..succeeded(1, 7)
      ..succeeded(1, 7)
      ..succeeded(2, 7)
      ..succeeded(3, 8);
    fail(4);
    await settle();
    expect(told, isEmpty);
    expect(downloadsDone.value, {7: 2, 8: 1});

    empty = true;
    await settle();
    expect(told.single.$1, 3);
    expect(told.single.$2, [4]);
    expect(downloadsDone.value, isEmpty);

    round.succeeded(5, 7);
    fail(6);
    failed.remove(6);
    triesAgain = true;
    await settle();
    expect(told, hasLength(1));
    expect(downloadsDone.value, {7: 1});

    triesAgain = false;
    fail(6);
    await settle();
    expect(told.last.$1, 1);
    expect(told.last.$2, [6]);
  });
}
