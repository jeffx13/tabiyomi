import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/l10n/generated/app_localizations.dart';
import 'package:mangayomi/modules/player/find_subtitles/subtitle_languages.dart';
import 'package:mangayomi/modules/player/find_subtitles/subtitle_providers.dart';
import 'package:mangayomi/modules/player/find_subtitles/trouble_words.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/http/service_net.dart';
import 'package:mangayomi/services/subtitles/subtitle_keys.dart';
import 'package:mangayomi/services/subtitles/subtitle_options.dart';
import 'package:mangayomi/services/subtitles/subtitle_source.dart';
import 'package:mangayomi/utils/toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';
import 'package:url_launcher/url_launcher.dart';

String _holds(AppLocalizations l10n, SubtitleSourceId source) =>
    switch (source) {
      SubtitleSourceId.jimaku => l10n.subtitle_source_jimaku,
      SubtitleSourceId.assrt => l10n.subtitle_source_assrt,
      _ => l10n.subtitle_source_subdl,
    };

class SubtitleSearchRows extends StatefulWidget {
  const SubtitleSearchRows({super.key, this.between});

  final Widget? between;

  @override
  State<SubtitleSearchRows> createState() => _SubtitleSearchRowsState();
}

class _SubtitleSearchRowsState extends State<SubtitleSearchRows> {
  late var _options = SubtitleOptions.read();
  var _kept = <SubtitleSourceId, bool>{};

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  void _set(SubtitleOptions options) {
    setState(() => _options = options);
    unawaited(options.save());
  }

  Future<void> _read() async {
    final kept = {
      for (final source in SubtitleKeys.sources)
        source: (await SubtitleKeys.read(source)).isNotEmpty,
    };
    if (mounted) setState(() => _kept = kept);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      children: [
        ShioriSettingsGroup(
          title: l10n.find_subtitles,
          children: [
            ShioriSwitchRow(
              title: l10n.subtitle_by_itself,
              value: _options.byItself,
              onChanged: (on) => _set(_options.copyWith(byItself: on)),
            ),
            ShioriSettingRow(
              title: l10n.subtitle_languages,
              subtitle: [
                for (final code in _options.languages)
                  subtitleLanguageName(context, code),
              ].join(', '),
              arrow: true,
              onTap: () => showSubtitleLanguagesSheet(
                context,
                chosen: _options.languages,
                onChanged: (codes) => _set(_options.copyWith(chosen: codes)),
              ),
            ),
          ],
        ),
        ?widget.between,
        ShioriSettingsGroup(
          title: l10n.subtitle_keys,
          footer: l10n.subtitle_sources_without_key(
            [
              for (final source in SubtitleSourceId.values)
                if (source.key == null) source.label,
            ].join(', '),
          ),
          children: [
            for (final source in SubtitleKeys.sources)
              ShioriSettingRow(
                title: source.label,
                subtitle: _holds(l10n, source),
                value: switch (_kept[source]) {
                  true => l10n.subtitle_key_added,
                  false => l10n.subtitle_key_missing,
                  null => null,
                },
                arrow: true,
                onTap: () async {
                  await showSubtitleKeySheet(context, source);
                  if (!mounted) return;
                  setState(() => _options = SubtitleOptions.read());
                  await _read();
                },
              ),
          ],
        ),
      ],
    );
  }
}

Future<bool> showSubtitleKeySheet(
  BuildContext context,
  SubtitleSourceId source,
) async =>
    await showShioriSheet<bool>(
      context,
      title: source.label,
      builder: (_) => _KeySheet(source),
    ) ??
    false;

class _KeySheet extends ConsumerStatefulWidget {
  const _KeySheet(this.source);

  final SubtitleSourceId source;

  @override
  ConsumerState<_KeySheet> createState() => _KeySheetState();
}

class _KeySheetState extends ConsumerState<_KeySheet> {
  final _field = TextEditingController();
  bool _stored = false, _checking = false;
  String? _refused;

  @override
  void initState() {
    super.initState();
    unawaited(
      SubtitleKeys.read(widget.source).then((key) {
        if (!mounted || key.isEmpty || _field.text.isNotEmpty) return;
        setState(() {
          _field.text = key;
          _stored = true;
        });
      }),
    );
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _keep() async {
    final key = _field.text.trim();
    if (key.isEmpty || _checking) return;
    setState(() {
      _checking = true;
      _refused = null;
    });
    final failure = await SubtitleKeys.check(
      widget.source,
      key,
      net: ref.read(subtitleNetProvider),
    );
    if (!mounted) return;
    if (failure?.trouble
        case ServiceTrouble.keyRefused || ServiceTrouble.refused) {
      setState(() {
        _checking = false;
        _refused = troubleWord(context.l10n, failure!.trouble);
      });
      return;
    }
    final written = await SubtitleKeys.write(widget.source, key);
    if (!mounted) return;
    if (!written) {
      setState(() => _checking = false);
      botToast(context.l10n.failed);
      return;
    }
    final options = SubtitleOptions.read();
    final adds =
        widget.source == SubtitleSourceId.jimaku &&
        !options.languages.contains('ja');
    if (adds) {
      await options.copyWith(chosen: [...options.languages, 'ja']).save();
      if (!mounted) return;
    }
    final l10n = context.l10n;
    final said = [
      if (failure != null) l10n.subtitle_key_unchecked,
      if (adds)
        l10n.subtitle_language_added(subtitleLanguageName(context, 'ja')),
    ];
    if (said.isNotEmpty) botToast(said.join('\n'));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ShioriSpace.s16,
        0,
        ShioriSpace.s16,
        ShioriSpace.s16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ShioriSpace.s12,
        children: [
          Text(
            l10n.subtitle_key_how(
              _holds(l10n, widget.source),
              Uri.parse(widget.source.key!).host,
            ),
            style: context.shiori.caption,
          ),
          TextField(
            controller: _field,
            autocorrect: false,
            enableSuggestions: false,
            textAlignVertical: TextAlignVertical.center,
            onSubmitted: (_) => _keep(),
            decoration: pasteDecoration(
              InputDecoration(hintText: l10n.subtitle_key, errorText: _refused),
              _field,
              onPasted: (_) => _keep(),
              trailing: _checking
                  ? const Padding(
                      padding: EdgeInsets.all(ShioriSpace.s12),
                      child: ShioriLoading.inline(),
                    )
                  : null,
            ),
          ),
          Row(
            spacing: ShioriSpace.s8,
            children: [
              Expanded(
                child: ShioriButton.secondary(
                  label: l10n.ask_get_key,
                  icon: Symbols.open_in_new_rounded,
                  maxLines: 2,
                  onPressed: () => launchUrl(
                    Uri.parse(widget.source.key!),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
              Expanded(
                child: ShioriButton(
                  label: l10n.save,
                  maxLines: 2,
                  onPressed: _keep,
                ),
              ),
            ],
          ),
          if (_stored)
            ShioriButton.quiet(
              label: l10n.remove,
              destructive: true,
              onPressed: () async {
                await SubtitleKeys.write(widget.source, '');
                if (context.mounted) Navigator.pop(context, true);
              },
            ),
        ],
      ),
    );
  }
}
