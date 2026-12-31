import 'package:mangayomi/modules/widgets/go_to_field.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/chapter_order.dart';
import 'package:mangayomi/utils/riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

final flashedChapterProvider = StateProvider<int?>(() => null);

typedef NumberAsked = ({double number, int? season});

Future<NumberAsked?> showGoToNumber(
  BuildContext context, {
  required bool episodes,
  required List<int> seasons,
  int? season,
}) => showShioriSheet<NumberAsked>(
  context,
  title: episodes ? context.l10n.go_to_episode : context.l10n.go_to_chapter,
  builder: (_) =>
      _GoToNumber(seasons: seasons, season: seasonAmong(seasons, season)),
);

class _GoToNumber extends StatefulWidget {
  const _GoToNumber({required this.seasons, required this.season});

  final List<int> seasons;
  final int? season;

  @override
  State<_GoToNumber> createState() => _GoToNumberState();
}

class _GoToNumberState extends State<_GoToNumber> {
  late int? _season = widget.season;

  @override
  Widget build(BuildContext context) => GoToField<double>(
    label: context.l10n.number_word,
    keyboard: const TextInputType.numberWithOptions(decimal: true),
    only: RegExp('[0-9.,]'),
    read: (typed) => double.tryParse(typed.replaceAll(',', '.')),
    onGo: (number) =>
        Navigator.pop<NumberAsked>(context, (number: number, season: _season)),
    above: widget.seasons.isEmpty
        ? null
        : Wrap(
            spacing: ShioriSpace.s8,
            children: [
              for (final season in widget.seasons)
                ChoiceChip(
                  label: Text(context.l10n.watch_order_season(season)),
                  selected: season == _season,
                  onSelected: (_) => setState(() => _season = season),
                ),
            ],
          ),
  );
}
