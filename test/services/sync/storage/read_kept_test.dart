import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/sync/storage/storage_providers.dart';

void main() {
  test(
    'what failed is tried again when next asked for, what came is kept',
    () async {
      var tries = 0;
      final kept = FutureProvider<int>((ref) async {
        ref.keepAlive();
        if (++tries == 1) throw StateError('no network');
        return tries;
      }, retry: (_, _) => null);
      final asks = Provider(
        (ref) =>
            () => readKept(ref, kept),
      );
      final container = ProviderContainer.test();
      final ask = container.read(asks);
      await expectLater(ask(), throwsStateError);
      expect(await ask(), 2);
      expect(await ask(), 2);
    },
  );
}
