import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/modules/manga_reader/widgets/color_filter_widget.dart';
import 'package:mangayomi/modules/reader_common/providers/chapter_display.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ChapterLine extends ConsumerWidget {
  const ChapterLine({
    super.key,
    required this.chapter,
    required this.background,
    this.asPage = false,
    this.sideways = false,
  });

  final Chapter chapter;

  final Color background;

  final bool asPage;

  final bool sideways;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manga = chapter.manga.value!;
    final tokens = context.shiori;
    final ink = ShioriColors.onFill(background);
    final rule = Expanded(
      child: Divider(
        height: 1,
        thickness: 1,
        color: ink.withValues(alpha: Alphas.hairline),
      ),
    );
    final name = Semantics(
      header: true,
      child: Text(
        chapterDisplayName(
          chapter,
          manga,
          context.l10n,
          byNumber: ref.watch(
            chapterNumberDisplayProvider.select(
              (ids) => ids.contains(manga.id),
            ),
          ),
        ),
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: tokens.text.meta.copyWith(color: ink),
      ),
    );
    final line = Padding(
      padding: const EdgeInsets.all(ShioriSpace.s16),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          spacing: ShioriSpace.s12,
          children: [
            rule,
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.75),
              child: name,
            ),
            rule,
          ],
        ),
      ),
    );
    final turned = sideways ? RotatedBox(quarterTurns: 3, child: line) : line;
    return asPage
        ? withPageFilters(
            // Antialiasing would show the background between this and a page
            ColoredBox(color: background, isAntiAlias: false, child: turned),
            context,
            ref,
          )
        : turned;
  }
}

class ChapterPill extends StatelessWidget {
  const ChapterPill({super.key, required this.title, required this.shown});

  final String title;
  final bool shown;

  @override
  Widget build(BuildContext context) {
    final tokens = context.shiori;
    final name = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShioriSpace.s16,
        vertical: ShioriSpace.s8,
      ),
      child: Text(
        title,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: tokens.text.meta.copyWith(
          color: tokens.color.fg,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: shown ? 1 : 0),
      duration: ShioriMotion.of(context, ShioriMotion.standard),
      // Remove at 0, glass left in the tree still counts as on screen
      builder: (context, opacity, _) => opacity <= 0
          ? const SizedBox.shrink()
          : ShioriGlass(
              radius: ShioriShape.pill,
              opacity: opacity,
              child: name,
            ),
    );
  }
}

class ReaderHint extends StatelessWidget {
  const ReaderHint({
    super.key,
    required this.mode,
    required this.chapter,
    required this.shown,
  });

  final String? mode;
  final String chapter;
  final bool shown;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: switch (mode) {
        null => ChapterPill(title: chapter, shown: shown),
        final mode => AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: ShioriMotion.of(context, ShioriMotion.standard),
          child: ShioriOverlayLabel(mode),
        ),
      },
    ),
  );
}
