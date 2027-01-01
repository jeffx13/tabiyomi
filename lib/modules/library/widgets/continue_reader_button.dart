import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/models/manga.dart';
import 'package:mangayomi/modules/library/widgets/continue_shelf.dart';
import 'package:mangayomi/modules/library/widgets/library_entry_utils.dart';
import 'package:mangayomi/modules/title/providers/state_providers.dart';
import 'package:mangayomi/providers/incognito_mode_state_provider.dart';
import 'package:mangayomi/providers/l10n_providers.dart';
import 'package:mangayomi/services/reader/next_chapter.dart';
import 'package:mangayomi/router/push_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

class ContinueReaderButton extends ConsumerWidget {
  final Manga entry;
  final int unread;

  const ContinueReaderButton({
    super.key,
    required this.entry,
    required this.unread,
  });

  static double _size(ShioriTokens tokens) => tokens.scaled(32);

  static double insetOf(BuildContext context) {
    final tokens = context.shiori;
    final size = _size(tokens);
    return ShioriSpace.s4 -
        (math.max(size, tokens.density.minTarget) - size) / 2;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isLongPressedStateProvider) ||
        unread == 0 &&
            !ref.watch(
              repeatedTitlesProvider.select((ids) => ids.contains(entry.id)),
            )) {
      return const SizedBox.shrink();
    }
    // Look up on tap, a watch per cell slows scrolling
    final tokens = context.shiori;
    final c = tokens.color;
    final size = _size(tokens);
    return Semantics(
      button: true,
      label: context.l10n.resume,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => _resume(context, ref),
        child: SizedBox.square(
          dimension: math.max(size, tokens.density.minTarget),
          child: Center(
            child: Material(
              color: c.accent,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _resume(context, ref),
                child: SizedBox.square(
                  dimension: size,
                  child: Icon(
                    Symbols.play_arrow_rounded,
                    fill: 1,
                    size: size * 0.6,
                    color: c.onAccent,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _resume(BuildContext context, WidgetRef ref) {
    final incognito = ref.read(incognitoModeStateProvider);
    if (lockedNextOf(entry, incognito: incognito) != null) {
      unawaited(
        onTapEntry(
          isLongPressed: false,
          ref: ref,
          context: context,
          entry: entry,
        ),
      );
      return;
    }
    final chapter =
        resumeTargetFor(entry, incognito: incognito) ??
        firstUnreadChapterFor(entry);
    pushMangaReaderView(
      context: context,
      chapter: chapter ?? entry.chapters.first,
    );
  }
}
