import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/book_reader/book_page_theme.dart';
import 'package:mangayomi/modules/book_reader/book_themes.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/read_aloud.dart';
import 'package:mangayomi/modules/read_aloud/read_aloud_skip_button.dart';
import 'package:mangayomi/modules/read_aloud/speech_part.dart';
import 'package:mangayomi/modules/read_aloud/voice_picker.dart';
import 'package:mangayomi/modules/widgets/over_bar.dart';
import 'package:mangayomi/modules/widgets/sleep_panel.dart';
import 'package:mangayomi/modules/widgets/speed_panel.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/utils/speed_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ReadAloudBar extends ConsumerStatefulWidget {
  const ReadAloudBar({
    super.key,
    required this.colors,
    required this.away,
    required this.onFollow,
    required this.language,
    this.compact = false,
    this.leading,
    this.onCallOff,
  });

  final BookTheme colors;

  final bool compact;
  final Widget? leading;

  final bool away;
  final VoidCallback onFollow;

  final String language;

  final VoidCallback? onCallOff;

  @override
  ConsumerState<ReadAloudBar> createState() => _ReadAloudBarState();
}

class _ReadAloudBarState extends ConsumerState<ReadAloudBar> {
  final _glass = GlobalKey();

  late final _speed = ValueNotifier(ref.read(ttsSpeechRateStateProvider));

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      ttsSpeechRateStateProvider,
      (_, speed) => _speed.value = speed,
    );
  }

  @override
  void dispose() {
    _speed.dispose();
    super.dispose();
  }

  void _open(Widget panel) => unawaited(
    showOverBar(
      context,
      bar: (screen) => placeOf(_glass, screen),
      glass: (context, shown, child) => Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: BookGlass(
            page: widget.colors,
            radius: ShioriShape.sheet,
            opacity: shown,
            child: child,
          ),
        ),
      ),
      child: panel,
    ),
  );

  void _openSpeed() => _open(
    SpeedPanel(
      speed: _speed,
      usual: 1,
      within: TtsSpeechRateState.within,
      onDrag: NovelTtsService.instance.setSpeed,
      onSet: (speed) {
        ref.read(ttsSpeechRateStateProvider.notifier).set(speed);
        NovelTtsService.instance.setSpeed(speed);
      },
    ),
  );

  void _openSleep() {
    final voice = ref.read(readAloudProvider.notifier);
    _open(
      SleepPanel(
        timer: voice.sleeper,
        stops: voice.sleepStops,
        after: voice.sleepStopsAfter,
        onSet: voice.setSleep,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ReadAloudBar(
      :colors,
      :away,
      :onFollow,
      :language,
      :compact,
      :leading,
      :onCallOff,
    ) = widget;
    final loading = onCallOff != null;
    final l10n = context.l10n;
    final tts = NovelTtsService.instance;
    final sleeper = ref.read(readAloudProvider.notifier).sleeper;
    final small = context.shiori.text.meta.copyWith(color: colors.faint);
    Widget button(String tooltip, Widget icon, VoidCallback? onPressed) =>
        Expanded(
          child: IconButton(
            tooltip: tooltip,
            constraints: const BoxConstraints(minHeight: 48, minWidth: 40),
            padding: EdgeInsets.zero,
            onPressed: onPressed,
            icon: icon,
          ),
        );
    Widget words(String text) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        style: context.shiori.text.meta.copyWith(
          color: colors.fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final speed = ValueListenableBuilder(
      valueListenable: _speed,
      builder: (context, speed, _) => button(
        '${l10n.tts_speed}: ${speedText(speed)}',
        words(speedText(speed)),
        _openSpeed,
      ),
    );
    List<Widget> transport(bool playing) => [
      button(
        l10n.tts_previous,
        const Icon(Symbols.skip_previous_rounded, fill: 1),
        loading
            ? null
            : () {
                onFollow();
                unawaited(tts.skipPrevious());
              },
      ),
      loading
          ? button(
              l10n.loading,
              SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  strokeCap: StrokeCap.round,
                  color: colors.link,
                ),
              ),
              null,
            )
          : button(
              playing ? l10n.tts_pause : l10n.tts_play,
              Icon(
                playing ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
                fill: 1,
                size: 32,
                color: colors.link,
              ),
              () {
                if (!playing) onFollow();
                unawaited(tts.toggle());
              },
            ),
      button(
        l10n.tts_next,
        const Icon(Symbols.skip_next_rounded, fill: 1),
        loading
            ? null
            : () {
                onFollow();
                unawaited(tts.skipNext());
              },
      ),
    ];
    final sleep = ValueListenableBuilder(
      valueListenable: sleeper.said,
      builder: (context, said, _) => button(
        switch (said) {
          (:final chapters?, minutes: _) =>
            '${l10n.book_sleep_timer}: ${l10n.n_chapters(chapters)}',
          (chapters: _, :final minutes?) =>
            '${l10n.book_sleep_timer}: ${l10n.book_sleep_in(minutes)}',
          _ => l10n.book_sleep_timer,
        },
        SleepGlyph(sleeper),
        loading ? null : _openSleep,
      ),
    );
    final close = button(
      l10n.tts_stop,
      const Icon(Symbols.close_rounded),
      onCallOff ?? () => unawaited(tts.stop()),
    );
    Widget whole(bool playing) {
      final total = tts.paragraphs.length;
      final at = tts.currentIndex + 1;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ShioriSpace.s16,
              ShioriSpace.s8,
              ShioriSpace.s16,
              0,
            ),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : at / total,
              minHeight: 3,
              borderRadius: BorderRadius.circular(ShioriShape.pill),
              color: colors.link,
              backgroundColor: colors.fg.withValues(alpha: 0.12),
            ),
          ),
          Row(
            children: [
              ReadAloudSkipButton(forward: false, onPressed: onFollow),
              Expanded(
                child: InkWell(
                  onTap: away ? onFollow : null,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 28,
                      minWidth: double.infinity,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                      child: Center(
                        heightFactor: 1,
                        child: away
                            ? Text.rich(
                                TextSpan(
                                  children: [
                                    WidgetSpan(
                                      alignment: PlaceholderAlignment.middle,
                                      child: Icon(
                                        Symbols.my_location_rounded,
                                        size: 16,
                                        color: colors.link,
                                      ),
                                    ),
                                    TextSpan(
                                      text: ' ${l10n.tts_back_to_voice}',
                                    ),
                                  ],
                                ),
                                textAlign: TextAlign.center,
                                style: small.copyWith(
                                  color: colors.fg,
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            : Text(
                                l10n.tts_paragraph_progress('$at', '$total'),
                                textAlign: TextAlign.center,
                                style: small,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              ReadAloudSkipButton(forward: true, onPressed: onFollow),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              textDirection: TextDirection.ltr,
              children: [
                ?leading,
                ...transport(playing),
                button(
                  l10n.book_voice,
                  const Icon(Symbols.record_voice_over_rounded),
                  () => showVoicePicker(context, language, reading: true),
                ),
                speed,
                sleep,
                close,
              ],
            ),
          ),
        ],
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: bookFloatingRoom,
          child: BookGlass(
            key: _glass,
            page: colors,
            radius: ShioriShape.sheet,
            child: IconTheme.merge(
              data: IconThemeData(color: colors.fg, size: 24),
              child: ListenableBuilder(
                listenable: tts,
                builder: (context, _) {
                  final playing = tts.state == TtsState.playing;
                  if (!compact) return whole(playing);
                  return Padding(
                    padding: const EdgeInsets.all(ShioriSpace.s4),
                    child: Row(
                      textDirection: TextDirection.ltr,
                      children: [
                        ?leading,
                        ...transport(playing),
                        away
                            ? button(
                                l10n.tts_back_to_voice,
                                Icon(
                                  Symbols.my_location_rounded,
                                  color: colors.link,
                                ),
                                onFollow,
                              )
                            : const Spacer(),
                        speed,
                        sleep,
                        close,
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
