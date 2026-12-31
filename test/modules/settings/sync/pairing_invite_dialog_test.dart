import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/settings/sync/device_sync/pairing_invite_dialog.dart';
import 'package:mangayomi/services/sync_host/sync_host_controller.dart';
import 'package:mangayomi_sync/mangayomi_sync.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/test_app.dart';

class _Host extends SyncHostController {
  var opened = 0;

  @override
  SyncHostState build() => const SyncHostState(running: true);

  @override
  Future<PairingInvite?> openPairing() async {
    opened++;
    final invite = PairingInvite(
      addresses: ['https://192.168.1.20:53319'],
      fingerprint: 'A1' * 32,
      code: 'K7Q2-M9XD-4TPA',
    );
    state = state.copyWith(invite: invite, pairingClosed: false);
    return invite;
  }

  @override
  void closePairing() => state = state.copyWith(clearInvite: true);

  void wrongCodes() => state = state.copyWith(pairingClosed: true);

  void runOut() => state = state.copyWith(inviteExpired: true);
}

void main() {
  Future<_Host> invite(WidgetTester tester) async {
    final host = _Host();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [syncHostControllerProvider.overrideWith(() => host)],
        child: testApp(
          Consumer(
            builder: (context, ref, _) => Scaffold(
              body: Builder(
                builder: (page) => TextButton(
                  onPressed: () => Navigator.push(
                    page,
                    MaterialPageRoute<void>(
                      builder: (context) => Scaffold(
                        body: TextButton(
                          onPressed: () => showPairingInvite(context, ref),
                          child: const Text('add'),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (final button in ['open', 'add']) {
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }
    expect(find.byType(InviteQrCode), findsOneWidget);
    return host;
  }

  for (final calledOff in [true, false]) {
    testWidgets('an invite ${calledOff ? 'called off' : 'used'} closes alone', (
      tester,
    ) async {
      final host = await invite(tester);
      if (calledOff) {
        await tester.tap(find.text('Cancel'));
      } else {
        host.closePairing();
      }
      await tester.pumpAndSettle();
      expect(find.byType(InviteQrCode), findsNothing);
      expect(find.text('add'), findsOneWidget);
    });
  }

  testWidgets('an invite wrong codes closed makes way for a new one', (
    tester,
  ) async {
    final host = await invite(tester);
    expect(find.text('New code'), findsNothing);

    host.wrongCodes();
    await tester.pumpAndSettle();
    expect(find.byType(InviteQrCode), findsNothing);
    expect(
      find.text('Pairing was closed after five wrong codes.'),
      findsOneWidget,
    );

    await tester.tap(find.text('New code'));
    await tester.pumpAndSettle();
    expect(host.opened, 2);
    expect(find.byType(InviteQrCode), findsOneWidget);
    expect(find.text('New code'), findsNothing);

    host.runOut();
    await tester.pumpAndSettle();
    expect(find.byType(InviteQrCode), findsNothing);
    expect(find.text('This code has expired.'), findsOneWidget);
    expect(find.text('New code'), findsOneWidget);
  });
}
