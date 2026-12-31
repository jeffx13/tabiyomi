import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/more/widgets/incognito.dart';
import 'package:mangayomi/modules/settings/track/discord_settings.dart';
import 'package:mangayomi/services/discord_rpc.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump_until.dart';
import '../support/test_app.dart';
import '../support/test_db.dart';

void main() {
  test('an outgoing reader cannot reset a newer chapter presence', () async {
    final rpc = _RecordingDiscordRPC();
    final outgoingReader = rpc.beginReaderSession();
    final incomingReader = rpc.beginReaderSession();

    await rpc.endReaderSession(outgoingReader);

    expect(rpc.idleCalls, 0);

    await rpc.endReaderSession(incomingReader);

    expect(rpc.idleCalls, 1);
  });

  testWidgets('hiding the status in incognito counts at once', (tester) async {
    final db = await tester.runAsync(openTestDb);
    final rpc = discordRpc = _Switches();
    addTearDown(() => discordRpc = null);
    await tester.pumpWidget(
      ProviderScope(child: testApp(const Scaffold(body: DiscordSettings()))),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DiscordSettings)),
    );
    final hide = find.text('Hide Discord RPC while in Incognito');
    await tester.tap(hide);
    await tester.pump();
    expect(rpc.calls, isEmpty);

    setIncognito(container, true);
    await tester.tap(hide);
    await tester.pump();
    expect(rpc.calls, ['disconnect']);
    await tester.tap(hide);
    await tester.pump();
    expect(rpc.calls, ['disconnect', 'connect']);
    await unmountAndClose(tester, db!);
  });
}

class _Switches extends _RecordingDiscordRPC {
  final calls = <String>[];

  @override
  Future<void> connect(dynamic ref) async => calls.add('connect');

  @override
  Future<void> disconnect() async => calls.add('disconnect');
}

class _RecordingDiscordRPC extends DiscordRPC {
  _RecordingDiscordRPC() : super(applicationId: 'test');

  int idleCalls = 0;

  @override
  Future<void> showIdleText() async {
    idleCalls++;
  }
}
