import 'package:mangayomi/modules/widgets/language_order.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/subtitles/subtitle_names.dart';
import 'package:mangayomi/utils/language.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

const _codes = [
  'zh-Hans', 'zh-Hant', 'en', 'ja', 'ko', 'es', 'fr', 'de', 'it', 'pt', //
  'ru', 'ar', 'hi', 'id', 'th', 'tr', 'vi', 'fa', 'pl', 'nl',
];

String subtitleLanguageName(BuildContext context, String code) =>
    switch (code) {
      'zh-Hans' => '简体中文',
      'zh-Hant' => '繁體中文',
      unknownLanguage => context.l10n.unknown,
      _ => languageName(context, code),
    };

class SubtitleLanguages extends StatelessWidget {
  const SubtitleLanguages({
    super.key,
    required this.chosen,
    required this.onChanged,
  });

  final List<String> chosen;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    NamedLanguage named(String code) =>
        (code: code, name: subtitleLanguageName(context, code));
    return LanguageOrder(
      help: context.l10n.subtitle_languages_help,
      chosen: [...chosen.map(named)],
      others: [
        for (final code in _codes)
          if (!chosen.contains(code)) named(code),
      ],
      keepsOne: true,
      onChanged: onChanged,
    );
  }
}

Future<void> showSubtitleLanguagesSheet(
  BuildContext context, {
  required List<String> chosen,
  required ValueChanged<List<String>> onChanged,
}) {
  var now = chosen;
  return showShioriSheet<void>(
    context,
    title: context.l10n.subtitle_languages,
    scrollable: false,
    builder: (_) => StatefulBuilder(
      builder: (_, set) => SubtitleLanguages(
        chosen: now,
        onChanged: (codes) {
          set(() => now = codes);
          onChanged(codes);
        },
      ),
    ),
  );
}
