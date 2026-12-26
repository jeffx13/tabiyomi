import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/utils/retry_when_online.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/connectivity.dart';

const _changes = MethodChannel('dev.fluttercommunity.plus/connectivity_status');

void main() {
  testWidgets('asks once, and not after it has left', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    mockConnectivity(messenger, () => ['none']);
    var asked = 0;
    Future<void> show({required bool there}) async {
      await tester.pumpWidget(
        there
            ? RetryWhenOnline(onRetry: () => asked++, child: const SizedBox())
            : const SizedBox(),
      );
      await tester.pump();
    }

    Future<void> connect() async {
      await messenger.handlePlatformMessage(
        _changes.name,
        const StandardMethodCodec().encodeSuccessEnvelope(['wifi']),
        (_) {},
      );
      await tester.pump();
    }

    await show(there: true);
    await connect();
    await connect();
    expect(asked, 1);

    await show(there: false);
    await show(there: true);
    await show(there: false);
    await connect();
    expect(asked, 1);
  });
}
