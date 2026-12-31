import 'dart:math';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/widgets/tv_pill.dart';
import 'package:mangayomi/utils/chapter_recognition.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:shiori/shiori.dart';

typedef ChapterRange = ({int start, String label});

List<ChapterRange> chapterRanges(
  String mangaTitle,
  List<Chapter> chapters, {
  required bool ascending,
  int size = 100,
}) {
  if (chapters.length <= size) return const [];
  final starts = [for (var i = 0; i < chapters.length; i += size) i];
  final ends = [
    for (final start in starts) ...[
      start,
      min(start + size, chapters.length) - 1,
    ],
  ];
  final recognition = ChapterRecognition();
  final found = [
    for (final i in ends)
      recognition.seasonAndNumberOf(mangaTitle, chapters[i]),
  ];
  final numbers = [
    for (final (_, number) in found)
      if (number != null && number < ChapterRecognition.largestChapterNumber)
        number,
  ];
  final counted =
      numbers.length == ends.length &&
      {for (final (season, _) in found) season}.length == 1 &&
      (numbers.isSorted((a, b) => a.compareTo(b)) ||
          numbers.isSorted((a, b) => b.compareTo(a)));
  final names = counted
      ? numbers
      : [for (final i in ends) ascending ? i + 1 : chapters.length - i];
  String shown(num n) => n == n.roundToDouble() ? '${n.round()}' : '$n';
  return [
    for (final (i, start) in starts.indexed)
      (
        start: start,
        label: {shown(names[2 * i]), shown(names[2 * i + 1])}.join('–'),
      ),
  ];
}

class ChapterRangeChips extends StatefulWidget {
  const ChapterRangeChips({
    super.key,
    required this.ranges,
    required this.onSelected,
    this.marked,
  });

  final List<ChapterRange> ranges;

  final ValueChanged<int> onSelected;

  final int? marked;

  @override
  State<ChapterRangeChips> createState() => _ChapterRangeChipsState();
}

class _ChapterRangeChipsState extends State<ChapterRangeChips> {
  final _marked = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.marked != null) _showMarked();
  }

  @override
  void didUpdateWidget(ChapterRangeChips old) {
    super.didUpdateWidget(old);
    if (widget.marked != null && widget.marked != old.marked) _showMarked();
  }

  void _showMarked() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final chip = _marked.currentContext;
    if (chip == null) return;
    Scrollable.of(chip).position
        .ensureVisible(chip.findRenderObject()!, alignment: 0.5);
  });

  Widget _chip(BuildContext context, ChapterRange range) {
    final (:start, :label) = range;
    final marked = start == widget.marked;
    return Padding(
      key: marked ? _marked : null,
      padding: const EdgeInsetsDirectional.only(end: ShioriSpace.s8),
      child: isTv
          ? Center(
              child: TvPill(
                label: label,
                selected: marked,
                onTap: () => widget.onSelected(start),
              ),
            )
          : ChoiceChip(
              label: Text(
                label,
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              selected: marked,
              onSelected: (_) => widget.onSelected(start),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.textScalerOf(context)
          .scale(context.shiori.density.minTarget),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final range in widget.ranges) _chip(context, range)],
        ),
      ),
    );
  }
}
