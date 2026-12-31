import 'package:collection/collection.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/widgets/go_to_field.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/utils/chapter_order.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

final flashedChapterProvider = StateProvider<int?>(() => null);

int _named(int season) => season == 0 ? 1 : season;

List<int> seasonsOf(String title, List<Chapter> chapters) {
  final recognition = ChapterRecognition();
  final numbers = [
    for (final chapter in chapters)
      recognition.seasonAndNumberOf(title, chapter),
  ];
  if (!seasonsStartOver(numbers)) return const [];
  return {
    for (final (season, number) in numbers)
      if (number != null) _named(season),
  }.toList()..sort();
}

({Chapter chapter, bool exact})? nearestChapter(
  String title,
  List<Chapter> chapters,
  double number, {
  int? season,
}) {
  final recognition = ChapterRecognition();
  Chapter? best;
  (int, double, double)? rank;
  for (final chapter in chapters) {
    final (s, n) = recognition.seasonAndNumberOf(title, chapter);
    if (n == null || n >= ChapterRecognition.largestChapterNumber) continue;
    if (season != null && _named(s) != season) continue;
    final aside =
        (chapter.isTrailer ?? false) ||
        ChapterRecognition.namesSpecial(title, chapter.name ?? '');
    final away = recognition
        .numbersOf(title, chapter)
        .map((own) => (own - number).abs())
        .min;
    final next = (aside ? 1 : 0, away, n);
    if (rank == null ||
        next.$1 < rank.$1 ||
        next.$1 == rank.$1 &&
            (next.$2 < rank.$2 || next.$2 == rank.$2 && next.$3 < rank.$3)) {
      (best, rank) = (chapter, next);
    }
  }
  return best == null ? null : (chapter: best, exact: rank!.$2 == 0);
}

typedef NumberAsked = ({double number, int? season});

Future<NumberAsked?> showGoToNumber(
  BuildContext context, {
  required bool episodes,
  required List<int> seasons,
  int? season,
}) => showShioriSheet<NumberAsked>(
  context,
  title: episodes ? context.l10n.go_to_episode : context.l10n.go_to_chapter,
  builder: (_) => _GoToNumber(
    seasons: seasons,
    season: season != null && seasons.contains(_named(season))
        ? _named(season)
        : seasons.lastOrNull,
  ),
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
