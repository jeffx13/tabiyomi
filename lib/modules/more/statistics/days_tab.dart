import 'dart:math';

import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/models/reading_day.dart';
import 'package:mangayomi/models/vocabulary_word.dart';
import 'package:mangayomi/modules/activity/activity_cover.dart';
import 'package:mangayomi/modules/more/statistics/day_sums.dart';
import 'package:mangayomi/modules/widgets/error_state.dart';
import 'package:mangayomi/modules/widgets/whole_text.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/repositories/manga_repository.dart';
import 'package:mangayomi/repositories/reading_day_repository.dart';
import 'package:mangayomi/repositories/vocabulary_repository.dart';
import 'package:mangayomi/utils/cached_network.dart';
import 'package:mangayomi/utils/duration_text.dart';
import 'package:mangayomi/utils/item_type_localization.dart';
import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class DaysTab extends StatefulWidget {
  const DaysTab({super.key});

  @override
  State<DaysTab> createState() => _DaysTabState();
}

class _DaysTabState extends State<DaysTab> with AutomaticKeepAliveClientMixin {
  late Stream<List<ReadingDay>> _days = readingDayRepository.watchDays();
  late final _words = vocabularyRepository.watchAll();
  var _stretch = Stretch.week;

  DateTime? _bar;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = context.l10n;
    return StreamBuilder<List<ReadingDay>>(
      stream: _days,
      builder: (context, days) {
        if (days.hasError) {
          return ErrorState(
            detail: days.error!,
            onRetry: () =>
                setState(() => _days = readingDayRepository.watchDays()),
          );
        }
        final rows = days.data;
        if (rows == null) {
          return ShioriLoadingRegion(
            label: l10n.loading,
            child: ListView(
              physics: const NeverScrollableScrollPhysics(),
              children: [for (var i = 0; i < 6; i++) const ShioriSkeletonRow()],
            ),
          );
        }
        return StreamBuilder<List<VocabularyWord>>(
          stream: _words,
          builder: (context, words) => _page(rows, words.data ?? const []),
        );
      },
    );
  }

  Widget _page(List<ReadingDay> rows, List<VocabularyWord> saved) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final today = DateUtils.dateOnly(DateTime.now());
    final firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final week = barsOf(Stretch.week, today, firstWeekday);
    bool inWeek(ReadingDay row) =>
        week.any((day) => ReadingDay.dayOf(day) == row.day);
    final weekSeconds = rows
        .where(inWeek)
        .fold(0, (sum, row) => sum + row.seconds);
    final newWords = saved
        .where((w) => w.createdAt >= week.first.millisecondsSinceEpoch)
        .length;

    final bars = barsOf(_stretch, today, firstWeekday);
    final chosen = bars.contains(_bar) ? _bar : null;
    final sums = byTitle(
      rows.where(
        (row) => chosen != null
            ? onBar(row, chosen, _stretch)
            : bars.any((bar) => onBar(row, bar, _stretch)),
      ),
    );
    final firstDay = rows.isEmpty
        ? null
        : ReadingDay.dateOf(rows.map((r) => r.day).reduce(min));
    final since = firstDay ?? today;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return ListView(
      padding: pageInsets(context),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ShioriSpace.s12,
            vertical: ShioriSpace.s16,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _figure(durationText(l10n, weekSeconds), l10n.stats_week_figure),
              _figure(
                l10n.stats_day_count(daysInARow(rows, today)),
                l10n.stats_in_a_row,
              ),
              _figure('$newWords', l10n.stats_words_saved),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
          child: ShioriSegmentedControl<Stretch>(
            segments: [
              ShioriSegment(value: Stretch.week, label: l10n.stats_week),
              ShioriSegment(value: Stretch.month, label: l10n.stats_month),
              ShioriSegment(value: Stretch.year, label: l10n.stats_year),
            ],
            selected: _stretch,
            onSelected: (stretch) => setState(() {
              _stretch = stretch;
              _bar = null;
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ShioriSpace.s16,
            ShioriSpace.s24,
            ShioriSpace.s16,
            ShioriSpace.s4,
          ),
          child: _DayBars(
            bars: bars,
            seconds: [
              for (final bar in bars)
                rows
                    .where((row) => onBar(row, bar, _stretch))
                    .fold(0, (sum, row) => sum + row.seconds),
            ],
            stretch: _stretch,
            today: today,
            chosen: chosen,
            onTap: (bar) => setState(() => _bar = bar == chosen ? null : bar),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
          child: Text(
            _stretch == Stretch.year
                ? l10n.stats_hours_a_month
                : l10n.stats_minutes_a_day,
            style: tokens.caption,
          ),
        ),
        if (today.difference(since).inDays < 7)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ShioriSpace.s16,
              ShioriSpace.s8,
              ShioriSpace.s16,
              0,
            ),
            child: Text(
              l10n.stats_counted_since(DateFormat.MMMd(locale).format(since)),
              style: tokens.caption,
            ),
          ),
        ShioriSectionHeader(
          overline: true,
          title: switch ((chosen, _stretch)) {
            (final bar?, Stretch.year) => DateFormat.yMMMM(locale).format(bar),
            (final bar?, _) => DateFormat.MMMEd(locale).format(bar),
            (null, Stretch.week) => l10n.stats_this_week,
            (null, Stretch.month) => l10n.stats_this_month,
            (null, Stretch.year) => l10n.stats_this_year,
          },
        ),
        if (sums.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s16),
            child: Text(l10n.stats_nothing, style: tokens.caption),
          ),
        for (final sum in sums) _TitleRow(sum),
      ],
    );
  }

  Widget _figure(String value, String name) {
    final tokens = context.shiori;
    final style = tokens.text.seriesTitle.copyWith(
      color: tokens.color.fg,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s4),
        child: Column(
          spacing: ShioriSpace.s4,
          children: [
            SizedBox(
              height: MediaQuery.textScalerOf(context)
                  .scale((style.fontSize ?? 20) * (style.height ?? 1.4)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value, style: style),
              ),
            ),
            WholeText(
              name,
              maxLines: 2,
              textAlign: TextAlign.center,
              style: tokens.caption,
            ),
          ],
        ),
      ),
    );
  }
}

class _DayBars extends StatelessWidget {
  const _DayBars({
    required this.bars,
    required this.seconds,
    required this.stretch,
    required this.today,
    required this.chosen,
    required this.onTap,
  });

  final List<DateTime> bars;
  final List<int> seconds;
  final Stretch stretch;
  final DateTime today;
  final DateTime? chosen;
  final ValueChanged<DateTime> onTap;

  static const _height = 160.0, _widest = 26.0, _gap = 2.0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final most = seconds.fold(1, max);
    final strong =
        chosen ??
        (stretch == Stretch.year ? DateTime(today.year, today.month) : today);
    final labels = tokens.caption.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final line = MediaQuery.textScalerOf(context)
        .scale((labels.fontSize ?? 12) * (labels.height ?? 1.4));
    String number(int s) => stretch == Stretch.year
        ? '${s > 0 && s < 3600 ? '<1' : (s / 3600).round()}'
        : '${wholeMinutes(s)}';
    bool toCome(DateTime bar) => bar.isAfter(today);
    String? under(DateTime bar) => switch (stretch) {
      Stretch.week => DateFormat.E(locale).format(bar),
      Stretch.month => bar.day % 7 == 1 ? '${bar.day}' : null,
      Stretch.year => DateFormat('MMMMM', locale).format(bar),
    };
    Widget free(String text) {
      final label = Text(text, maxLines: 1, softWrap: false, style: labels);
      return SizedBox(
        height: line,
        child: stretch == Stretch.month
            ? OverflowBox(maxWidth: double.infinity, child: label)
            : FittedBox(fit: BoxFit.scaleDown, child: label),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, bar) in bars.indexed)
          Expanded(
            child: Semantics(
              button: !toCome(bar),
              label: toCome(bar)
                  ? null
                  : '${stretch == Stretch.year ? DateFormat.yMMMM(locale).format(bar) : DateFormat.MMMEd(locale).format(bar)}, '
                        '${durationText(l10n, seconds[i])}',
              excludeSemantics: true,
              onTap: toCome(bar) ? null : () => onTap(bar),
              child: InkWell(
                onTap: toCome(bar) ? null : () => onTap(bar),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _gap / 2),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: ShioriSpace.s4,
                    children: [
                      SizedBox(
                        height: line + ShioriSpace.s4 + _height,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          spacing: ShioriSpace.s4,
                          children: [
                            free(
                              !toCome(bar) &&
                                      (stretch != Stretch.month ||
                                          bar == strong)
                                  ? number(seconds[i])
                                  : '',
                            ),
                            Container(
                              width: _widest,
                              height: max(_gap, _height * seconds[i] / most),
                              decoration: BoxDecoration(
                                color: bar == strong
                                    ? tokens.color.accent
                                    : tokens.color.accent.withValues(
                                        alpha: Alphas.disabled,
                                      ),
                                borderRadius: BorderRadius.circular(
                                  ShioriShape.badge,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      free(under(bar) ?? ''),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _TitleRow extends StatefulWidget {
  const _TitleRow(this.sum);

  final TitleSum sum;

  @override
  State<_TitleRow> createState() => _TitleRowState();
}

class _TitleRowState extends State<_TitleRow> {
  Manga? _titleOf(ReadingDay row) {
    final link = row.link ?? '';
    final there = link.isEmpty
        ? null
        : mangaRepository.findBySourceLinkAndItemType(
            row.source,
            row.lang,
            link,
            row.itemType,
          );
    return there ?? mangaRepository.findByName(row.name, row.itemType);
  }

  Future<void> _open(Manga manga) async {
    await context.push('/manga-reader/detail', extra: manga.id);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.shiori;
    final sum = widget.sum;
    final row = sum.last;
    final manga = _titleOf(row);
    final about = [
      row.audio ? l10n.audiobook : sum.itemType.localized(l10n),
      if (sum.characters > 0) l10n.stats_characters(sum.characters),
      if (sum.words > 0) l10n.stats_words(sum.words),
      if (sum.itemType == ItemType.anime && sum.episodes.isNotEmpty)
        l10n.n_episodes(sum.episodes.length),
    ].join(' · ');
    return ShioriListRow(
      leading: manga != null
          ? ActivityCover(manga)
          : const Padding(
              padding: EdgeInsets.symmetric(vertical: ShioriSpace.s4),
              child: ShioriThumbnail(
                width: ActivityCover.width,
                height: ActivityCover.height,
                child: MissingCover(),
              ),
            ),
      title: row.name,
      titleMaxLines: 2,
      subtitle: about,
      trailing: Text(
        durationText(l10n, sum.seconds),
        style: tokens.text.row.copyWith(color: tokens.color.fg),
      ),
      onTap: manga == null ? null : () => _open(manga),
    );
  }
}
