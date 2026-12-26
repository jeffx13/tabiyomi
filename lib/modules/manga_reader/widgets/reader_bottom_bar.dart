import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mangayomi/models/bar_buttons.dart';
import 'package:mangayomi/modules/manga_reader/widgets/custom_value_indicator_shape.dart';
import 'package:mangayomi/modules/reader_common/widgets/reader_app_bar.dart';
import 'package:mangayomi/modules/widgets/bar_buttons_sheet.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ReaderBottomBar extends StatelessWidget {
  const ReaderBottomBar({
    super.key,
    required this.opacity,
    required this.hasPreviousChapter,
    required this.hasNextChapter,
    required this.onPreviousChapter,
    required this.onNextChapter,
    required this.onSliderChanged,
    required this.onSliderChangeEnd,
    required this.currentPageListenable,
    required this.totalPages,
    required this.currentIndexLabel,
    required this.onPageNumber,
    required this.isReverseHorizontal,
    required this.actions,
  });

  final double opacity;
  final bool hasPreviousChapter;
  final bool hasNextChapter;
  final VoidCallback onPreviousChapter;
  final VoidCallback onNextChapter;
  final ValueChanged<int> onSliderChanged;
  final ValueChanged<int> onSliderChangeEnd;
  final ValueListenable<int> currentPageListenable;
  final int totalPages;
  final String Function(int currentIndex) currentIndexLabel;

  final VoidCallback onPageNumber;
  final bool isReverseHorizontal;
  final List<ShioriBarAction> actions;

  static const margin = ShioriSpace.s8;

  static const sliderEnd = ShioriSpace.s4 + 48 + _figure;
  static const _figure = 32.0;

  static double heightAbove(BuildContext context, {bool names = true}) =>
      readerBarGap(context) +
      ShioriSpace.s4 * 2 +
      context.shiori.density.minTarget +
      ShioriActionBar.heightOf(context, names: names) +
      ShioriSpace.s8;

  @override
  Widget build(BuildContext context) {
    return ShioriGlass(
      radius: ShioriShape.sheet,
      opacity: opacity,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: ShioriSpace.s4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s4),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: _slider(context),
                ),
              ),
              ChosenActionBar(bar: BarOf.manga, actions: actions),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slider(BuildContext context) {
    final tokens = context.shiori;
    final c = tokens.color;
    Widget mirrored(Widget child) =>
        Transform.scale(scaleX: isReverseHorizontal ? -1 : 1, child: child);
    final style = tokens.text.meta.copyWith(color: c.fg);
    Widget figure(Widget child) => mirrored(
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: _figure),
        child: Center(
          child: FittedBox(fit: BoxFit.scaleDown, child: child),
        ),
      ),
    );
    Widget chapter(IconData icon, String tooltip, VoidCallback? onPressed) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          iconSize: tokens.scaled(20),
          icon: Icon(icon),
        );
    return mirrored(
      SizedBox(
        height: tokens.density.minTarget,
        child: Row(
          children: [
            chapter(
              Symbols.skip_previous_rounded,
              context.l10n.previous_chapter,
              hasPreviousChapter ? onPreviousChapter : null,
            ),
            Semantics(
              button: true,
              onTapHint: context.l10n.reader_go_to_page,
              child: InkWell(
                borderRadius: BorderRadius.circular(ShioriShape.badge),
                onTap: totalPages > 1 ? onPageNumber : null,
                child: SizedBox(
                  height: tokens.density.minTarget,
                  child: figure(
                    ValueListenableBuilder<int>(
                      valueListenable: currentPageListenable,
                      builder: (context, page, _) => Text(
                        currentIndexLabel(page),
                        maxLines: 1,
                        style: style,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: totalPages > 0 ? _track(context) : const SizedBox.shrink(),
            ),
            figure(
              Text(
                '$totalPages',
                maxLines: 1,
                style: style.copyWith(color: c.fgMuted),
              ),
            ),
            chapter(
              Symbols.skip_next_rounded,
              context.l10n.next_chapter,
              hasNextChapter ? onNextChapter : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _track(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: currentPageListenable,
    builder: (context, page, _) {
      final last = (totalPages - 1).toDouble();
      return SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: ShioriSpace.s4,
          thumbShape: const RoundSliderThumbShape(
            enabledThumbRadius: ShioriSpace.s8,
          ),
          overlayShape: const RoundSliderOverlayShape(
            overlayRadius: ShioriSpace.s16,
          ),
          tickMarkShape: SliderTickMarkShape.noTickMark,
          inactiveTrackColor: context.shiori.color.fg.withValues(
            alpha: Alphas.hairline,
          ),
          valueIndicatorShape: CustomValueIndicatorShape(
            tranform: isReverseHorizontal,
          ),
        ),
        child: Slider(
          padding: const EdgeInsets.symmetric(horizontal: ShioriSpace.s12),
          onChanged: (value) => onSliderChanged(value.round()),
          onChangeEnd: (value) => onSliderChangeEnd(value.round()),
          divisions: totalPages <= 1 ? null : totalPages - 1,
          value: min(page.toDouble(), last),
          label: currentIndexLabel(page),
          semanticFormatterCallback: (v) =>
              '${currentIndexLabel(v.round())} / $totalPages',
          min: 0,
          max: last,
        ),
      );
    },
  );
}
