import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:mangayomi/modules/book_reader/book_reader_options.dart';
import 'package:mangayomi/modules/read_aloud/azure_speech_settings.dart';
import 'package:mangayomi/modules/read_aloud/azure_speech_setup.dart';
import 'package:mangayomi/modules/read_aloud/novel_tts_service.dart';
import 'package:mangayomi/modules/read_aloud/speech_engine.dart';
import 'package:mangayomi/modules/read_aloud/speech_rules_page.dart';
import 'package:mangayomi/modules/read_aloud/tts_settings_tab.dart';
import 'package:mangayomi/modules/read_aloud/voice_samples.dart';
import 'package:mangayomi/modules/read_aloud/voices.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/reader_state_provider.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

void showVoicePicker(
  BuildContext context,
  String language, {
  bool dialogue = false,
  bool reading = false,
}) => unawaited(
  showShioriSheet<void>(
    context,
    title: dialogue ? context.l10n.tts_dialogue_voice : context.l10n.book_voice,
    maxHeightFactor: 0.8,
    builder: (_) => _VoiceSheet(language, dialogue: dialogue, reading: reading),
  ),
);

class _VoiceSheet extends ConsumerStatefulWidget {
  const _VoiceSheet(
    this.language, {
    required this.dialogue,
    required this.reading,
  });

  final String language;
  final bool dialogue;
  final bool reading;

  @override
  ConsumerState<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends ConsumerState<_VoiceSheet> {
  late final _key = voiceKey(widget.language);
  late final _want = speechLocale(widget.language).toLowerCase();

  List<Voice>? _installed;

  ({List<Voice> voices, int used})? _azure;

  bool _all = false;

  late final AppLifecycleListener _lifecycle;

  Object? _heard;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_loadInstalled()),
    );
    unawaited(_loadInstalled());
    unawaited(_loadAzure());
  }

  @override
  void dispose() {
    if (_heard != null) unawaited(NovelTtsService.instance.endSample());
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _loadInstalled() async {
    List<Voice> voices;
    try {
      voices = await NovelTtsService.instance.getVoices();
    } catch (_) {
      voices = const [];
    }
    if (mounted) setState(() => _installed = _ours(voices)..sort(_order));
  }

  Future<void> _loadAzure() async {
    final set = (await AzureSpeechSettings.load()).isSet;
    final used = set ? await (await azureUsage()).charactersThisMonth() : 0;
    if (!mounted) return;
    setState(() => _azure = set ? (voices: azureFavorites, used: used) : null);
    if (!set) return;
    final voices = await azureVoices();
    if (mounted) setState(() => _azure = (voices: voices, used: used));
  }

  Future<void> _setUpAzure() async {
    if (!await showAzureSpeechSetup(context)) return;
    NovelTtsService.instance.retryCloud();
    await _loadAzure();
  }

  List<Voice> _ours(List<Voice> voices) => [
    for (final key in {_key, if (_want.startsWith('zh')) 'yue'})
      for (final v in voices)
        if (voiceKey(v['locale'] ?? '') == key) v,
  ];

  int _order(Voice a, Voice b) {
    int rank(Voice v) => switch (v['quality']) {
      _ when voiceKey(v['locale'] ?? '') != _key => 3,
      'premium' => 0,
      'enhanced' => 1,
      _ => 2,
    };
    int region(Voice v) =>
        speechLocale(v['locale'] ?? '').toLowerCase() == _want ? 0 : 1;
    for (final order in [
      rank(a) - rank(b),
      region(a) - region(b),
      '${a['name']}'.compareTo('${b['name']}'),
    ]) {
      if (order != 0) return order;
    }
    return 0;
  }

  Map<String, Voice> _keptIn(BookReaderOptions o) =>
      widget.dialogue ? o.dialogueVoices : o.voices;

  Future<void> _hear(Object row, Voice? voice) async {
    final tts = NovelTtsService.instance;
    if (_heard == row) {
      setState(() => _heard = null);
      return tts.endSample();
    }
    setState(() => _heard = row);
    final locale = voice?['locale'] ?? _want;
    try {
      await tts.sample(
        voiceSample(locale),
        locale: _want,
        voice: voice,
        rate: ref.read(ttsSpeechRateStateProvider),
        pitch: ref.read(ttsPitchStateProvider),
      );
    } on SpeechEngineError catch (e) {
      if (mounted) botToast(context.l10n.tts_error('$e'), second: 3);
    }
    if (!mounted || _heard != row) return;
    setState(() => _heard = null);
    await tts.endSample();
  }

  Widget _trailing(Object row, Voice? voice, {required bool chosen}) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: ShioriSpace.s4,
    children: [
      if (chosen) const Icon(Symbols.check_rounded),
      IconButton(
        tooltip: _heard == row ? context.l10n.stop : context.l10n.play,
        icon: Icon(
          _heard == row
              ? Symbols.stop_circle_rounded
              : Symbols.play_circle_rounded,
        ),
        onPressed: () => unawaited(_hear(row, voice)),
      ),
    ],
  );

  void _choose(Voice? v) {
    if (_heard != null) {
      setState(() => _heard = null);
      unawaited(NovelTtsService.instance.endSample());
    }
    ref.read(bookReaderOptionsProvider.notifier).set((o) {
      final voices = {..._keptIn(o)}..remove(_key);
      if (v != null) {
        voices[_key] = {
          for (final k in const [
            'engine',
            'name',
            'locale',
            'label',
            'identifier',
          ])
            k: ?v[k],
        };
      }
      if (widget.dialogue) {
        o.dialogueVoices = voices;
      } else {
        o.voices = voices;
      }
    });
  }

  String _about(Voice v) {
    final l10n = context.l10n;
    final locale = v['locale'] ?? '';
    final cloud = isCloudVoice(v);
    return [
      if (cloud) 'Azure' else if (isApple) 'Apple',
      languageLabel(locale),
      if (cloud) ...locale.split('-').skip(2),
      if (v['quality'] == 'premium') l10n.book_voice_premium,
      if (v['quality'] == 'enhanced') l10n.book_voice_enhanced,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final installed = _installed ?? const <Voice>[];
    final best =
        (_azure == null ? null : azureVoiceFor(_key)) ??
        bestVoice(installed, _want);
    final azure = _azure == null ? const <Voice>[] : _ours(_azure!.voices);
    final options = ref.watch(bookReaderOptionsProvider);
    Voice? had(Voice? kept) =>
        kept != null &&
            (isCloudVoice(kept)
                ? _azure != null
                : installed.any((v) => sameVoice(v, kept)))
        ? kept
        : null;
    final chosen = had(_keptIn(options)[_key]);
    final dialogue = had(options.dialogueVoices[_key]);
    bool isChosen(Voice v) => chosen != null && sameVoice(v, chosen);
    Widget row(Voice v) => ShioriSettingRow(
      title: v['label'] ?? '${v['name']}',
      subtitle: _about(v),
      trailing: _trailing(
        v['identifier'] ?? '${v['name']}',
        v,
        chosen: isChosen(v),
      ),
      onTap: () => _choose(v),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.reading) ...[
          const TtsSettingsTab(inReader: true),
          ShioriSettingRow(
            icon: Symbols.spellcheck_rounded,
            title: l10n.speech_rules,
            arrow: true,
            onTap: () => unawaited(showSpeechRules(context)),
          ),
          ShioriSettingRow(
            icon: Symbols.format_quote_rounded,
            title: l10n.tts_dialogue_voice,
            subtitle: dialogue == null
                ? l10n.off
                : '${dialogue['label'] ?? dialogue['name']}'
                      ' · ${_about(dialogue)}',
            arrow: true,
            onTap: () =>
                showVoicePicker(context, widget.language, dialogue: true),
          ),
          const Divider(),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: ShioriGroupLabel(
            languageLabel(widget.language).split(' (').first,
          ),
        ),
        if (widget.dialogue)
          ShioriSettingRow(
            title: l10n.off,
            subtitle: l10n.tts_dialogue_voice_off,
            trailing: chosen == null ? const Icon(Symbols.check_rounded) : null,
            onTap: () => _choose(null),
          )
        else
          ShioriSettingRow(
            title: l10n.tts_voice_automatic,
            subtitle: best == null
                ? l10n.tts_voice_system
                : '${best['label'] ?? best['name']} · ${_about(best)}',
            trailing: _trailing('', best, chosen: chosen == null),
            onTap: () => _choose(null),
          ),
        for (final (i, v) in azure.indexed)
          if (_all || i < 4 || isChosen(v)) row(v),
        if (chosen != null && isCloudVoice(chosen) && !azure.any(isChosen))
          row(chosen),
        if (!_all && azure.length > 4)
          ShioriSettingRow(
            icon: Symbols.expand_more_rounded,
            title: l10n.show_more,
            onTap: () => setState(() => _all = true),
          ),
        for (final v in installed) row(v),
        if (!widget.dialogue)
          ShioriSettingRow(
            icon: Symbols.cloud_rounded,
            title: l10n.tts_azure,
            subtitle: _azure == null
                ? l10n.tts_azure_about
                : l10n.tts_azure_usage(
                    NumberFormat.decimalPattern().format(_azure!.used),
                  ),
            onTap: () => unawaited(_setUpAzure()),
          ),
        if (!widget.dialogue &&
            isApple &&
            isMobile &&
            _installed != null &&
            best == null &&
            _azure == null)
          ShioriSettingRow(
            icon: Symbols.download_rounded,
            title: l10n.book_voice_download,
            subtitle: l10n.book_voice_download_how,
          ),
        const SizedBox(height: ShioriSpace.s16),
      ],
    );
  }
}
