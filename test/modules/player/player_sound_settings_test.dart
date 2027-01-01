import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/models/settings.dart';
import 'package:mangayomi/modules/player/utils/player_setup.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/providers/player_audio_state_provider.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_until.dart';
import '../../support/test_db.dart';

void main() {
  testWidgets('a player that plays on follows the sound settings', (
    tester,
  ) async {
    final db = (await tester.runAsync(openTestDb))!;
    final told = <(String, String)>[];
    late WidgetRef ref;
    late PlayerSetup setup;
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, r, _) {
            ref = r;
            return const SizedBox();
          },
        ),
      ),
    );
    setup = PlayerSetup(ref, SeriesPicks(), null)
      ..followSound((name, value) async => told.add((name, value)));

    Future<void> change(void Function() set) async {
      told.clear();
      set();
      await tester.pump();
    }

    final channel = ref.read(audioChannelStateProvider.notifier);
    await change(() => channel.set(AudioChannel.mono));
    expect(told, [('audio-channels', 'mono')]);
    await change(() => channel.set(AudioChannel.reverseStereo));
    expect(told.map((t) => t.$1), ['audio-channels', 'af']);
    await change(
      () =>
          ref.read(enableAudioPitchCorrectionStateProvider.notifier).set(false),
    );
    expect(told, [('audio-pitch-correction', 'no')]);
    await change(
      () => ref.read(audioPreferredLangStateProvider.notifier).set('ja'),
    );
    expect(told, [('alang', 'ja')]);
    expect(setup.audioLanguages, 'ja');
    await unmountAndClose(tester, db);
  });
}
