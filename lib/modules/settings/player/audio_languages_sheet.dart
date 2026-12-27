import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/modules/player/utils/audio_track_label.dart';
import 'package:mangayomi/modules/player/utils/series_picks.dart';
import 'package:mangayomi/modules/widgets/language_order.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/providers/player_audio_state_provider.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

Future<void> showAudioLanguagesSheet(BuildContext context) =>
    showShioriSheet<void>(
      context,
      title: context.l10n.audio_preferred_languages,
      scrollable: false,
      builder: (_) => const _AudioLanguages(),
    );

final List<NamedLanguage> _offered = () {
  final names = {
    for (final MapEntry(key: name, value: code) in languagesMap.entries)
      if (code != 'all' && code != 'es-la') code: name,
  };
  return [for (final code in names.keys) (code: code, name: names[code]!)];
}();

String audioLanguageName(String code) =>
    _offered
        .where((o) => audioTrackLanguagesMatch(code.toLowerCase(), o.code))
        .firstOrNull
        ?.name ??
    completeLanguageName(code);

class _AudioLanguages extends ConsumerWidget {
  const _AudioLanguages();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stored = ref.watch(audioPreferredLangStateProvider);
    final known = audioLanguagesOf(stored);
    return LanguageOrder(
      help: context.l10n.audio_languages_help,
      chosen: [
        for (final code in stored.split(',').map((code) => code.trim()))
          if (code.isNotEmpty) (code: code, name: audioLanguageName(code)),
      ],
      others: [
        for (final language in _offered)
          if (!known.any(
            (code) =>
                code == language.code ||
                audioTrackLanguagesMatch(code, language.code),
          ))
            language,
      ],
      onChanged: (codes) => ref
          .read(audioPreferredLangStateProvider.notifier)
          .set(codes.join(',')),
    );
  }
}
